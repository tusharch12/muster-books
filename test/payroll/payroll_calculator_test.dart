import 'package:flutter_app/src/core/attendance_cycle.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/models/attendance_entry.dart';
import 'package:flutter_app/src/models/business_settings.dart';
import 'package:flutter_app/src/models/wage.dart';
import 'package:flutter_app/src/models/worker.dart';
import 'package:flutter_app/src/payroll/payroll_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

// October 2026 is 31 days, starts on a Thursday, Sundays fall on 4/11/18/25.
// April 2026 is 30 days. February 2026 is 28 days and starts on a Sunday.
final _oct = CycleResolver().cycleFor(DateTime(2026, 10, 15));
final _apr = CycleResolver().cycleFor(DateTime(2026, 4, 15));
final _feb = CycleResolver().cycleFor(DateTime(2026, 2, 15));

/// 26 Sep 2026 .. 25 Oct 2026 - 30 days, keyed by the month it ends in.
final _wageCycle = const CycleResolver(cycleStartDay: 26)
    .cycleFor(DateTime(2026, 10, 5));

final _hired = DateTime(2020, 1, 1);

Worker _worker({
  WageType type = WageType.monthly,
  DateTime? joiningDate,
  DateTime? exitDate,
}) =>
    Worker(
      id: 'w1',
      name: 'Ramesh',
      wageType: type,
      joiningDate: joiningDate ?? _hired,
      exitDate: exitDate,
    );

Wage _wage(
  double amount, {
  WageType type = WageType.monthly,
  DateTime? from,
  DateTime? to,
  double? otHourlyRate,
}) =>
    Wage(
      id: 'wage-${amount.toStringAsFixed(0)}-${dateKeyOf(from ?? _hired)}',
      wageType: type,
      amount: amount,
      effectiveFrom: from ?? _hired,
      effectiveTo: to,
      otHourlyRate: otHourlyRate,
    );

AttendanceEntry _entry(
  DateTime date,
  AttendanceStatus status, {
  double otHours = 0,
  String cycleKey = '2026-10',
}) =>
    AttendanceEntry(
      workerId: 'w1',
      date: date,
      cycleKey: cycleKey,
      status: status,
      otHours: otHours,
      markedBy: 'owner',
      markedAt: date,
    );

/// Marks every day of [cycle] with [status].
List<AttendanceEntry> _fill(
  AttendanceCycle cycle,
  AttendanceStatus status, {
  Map<int, AttendanceStatus> overridesByDay = const {},
}) =>
    cycle.days
        .map((d) => _entry(
              d,
              overridesByDay[d.day] ?? status,
              cycleKey: cycle.key,
            ))
        .toList();

/// Marks [days] of October 2026 with [status].
List<AttendanceEntry> _octDays(List<int> days, AttendanceStatus status,
        {double otHours = 0}) =>
    days.map((d) => _entry(DateTime(2026, 10, d), status, otHours: otHours))
        .toList();

void main() {
  group('monthly - the full-attendance invariant', () {
    for (final c in [_oct, _apr, _feb]) {
      test('${c.dayCount}-day cycle (${c.key}) pays exactly the salary', () {
        final result = const PayrollCalculator(settings: BusinessSettings())
            .compute(
          worker: _worker(),
          wages: [_wage(30000)],
          entries: _fill(c, AttendanceStatus.present),
          cycle: c,
          holidays: const [],
        );

        expect(c.dayCount, anyOf(28, 29, 30, 31));
        expect(result.eligibleDays, c.dayCount);
        expect(result.lopDays, 0);
        expect(result.basePay, 30000.0);
        expect(result.netPay, 30000.0);
        expect(result.notMarkedDays, 0);
        expect(result.countOf(AttendanceStatus.present), c.dayCount);
      });
    }

    test('26th-to-25th wage cycle also lands exactly on the salary', () {
      expect(_wageCycle.start, DateTime(2026, 9, 26));
      expect(_wageCycle.end, DateTime(2026, 10, 25));
      expect(_wageCycle.dayCount, 30);
      expect(_wageCycle.key, '2026-10');

      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [_wage(24000)],
        entries: _fill(_wageCycle, AttendanceStatus.present),
        cycle: _wageCycle,
        holidays: const [],
      );

      expect(result.basePay, 24000.0);
      expect(result.perDay, closeTo(800, 1e-9));
    });
  });

  group('monthly - deductions', () {
    test('2 absents and a half day dock 2.5 days', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [_wage(30000)],
        entries: _fill(
          _oct,
          AttendanceStatus.present,
          overridesByDay: const {
            6: AttendanceStatus.absent,
            7: AttendanceStatus.absent,
            8: AttendanceStatus.halfDay,
          },
        ),
        cycle: _oct,
        holidays: const [],
      );

      final perDay = 30000 / 31;
      expect(result.perDay, closeTo(perDay, 1e-9));
      expect(result.lopDays, 2.5);
      expect(result.basePay, closeTo(30000 - 2.5 * perDay, 1e-9));
      expect(result.countOf(AttendanceStatus.absent), 2);
      expect(result.countOf(AttendanceStatus.halfDay), 1);
      expect(result.countOf(AttendanceStatus.present), 28);
      // Statuses nobody landed on are left out of the map entirely.
      expect(result.counts.containsKey(AttendanceStatus.paidLeave), isFalse);
    });

    test('paid leave does not dock a monthly worker', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [_wage(30000)],
        entries: _fill(
          _oct,
          AttendanceStatus.present,
          overridesByDay: const {
            9: AttendanceStatus.paidLeave,
            10: AttendanceStatus.paidLeave,
            11: AttendanceStatus.paidLeave,
          },
        ),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.lopDays, 0);
      expect(result.basePay, 30000.0);
      expect(result.countOf(AttendanceStatus.paidLeave), 3);
    });
  });

  group('monthly - salary divisors', () {
    // Oct 2026: 31 days, 4 Sundays, plus two declared holidays on working
    // days -> 25 actual working days.
    final holidays = [
      Holiday(date: DateTime(2026, 10, 2), name: 'Gandhi Jayanti'),
      Holiday(date: DateTime(2026, 10, 15), name: 'Local festival'),
    ];

    double perDayFor(SalaryDivisor divisor) =>
        PayrollCalculator(
          settings: BusinessSettings(salaryDivisor: divisor),
        )
            .compute(
              worker: _worker(),
              wages: [_wage(31000)],
              entries: const [],
              cycle: _oct,
              holidays: holidays,
            )
            .perDay;

    test('calendar divides by the cycle length', () {
      expect(perDayFor(SalaryDivisor.calendar), closeTo(31000 / 31, 1e-9));
    });

    test('fixed30 divides by 30', () {
      expect(perDayFor(SalaryDivisor.fixed30), closeTo(31000 / 30, 1e-9));
    });

    test('fixed26 divides by 26', () {
      expect(perDayFor(SalaryDivisor.fixed26), closeTo(31000 / 26, 1e-9));
    });

    test('workingDays drops weekly offs and holidays', () {
      expect(perDayFor(SalaryDivisor.workingDays), closeTo(31000 / 25, 1e-9));
    });

    test('a holiday landing on a weekly off is only removed once', () {
      // 18 Oct 2026 is a Sunday, so declaring it a holiday changes nothing.
      const calc = PayrollCalculator(
        settings: BusinessSettings(salaryDivisor: SalaryDivisor.workingDays),
      );
      final divisor = calc.divisorFor(
        cycle: _oct,
        holidays: [Holiday(date: DateTime(2026, 10, 18), name: 'On a Sunday')],
      );
      expect(divisor, 27); // 31 - 4 Sundays
    });
  });

  group('monthly - mid-cycle employment', () {
    test('a joiner on the 18th is pro-rated to 14 eligible days', () {
      final worker = _worker(joiningDate: DateTime(2026, 10, 18));
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: worker,
        wages: [_wage(30000, from: DateTime(2026, 10, 18))],
        entries: _fill(_oct, AttendanceStatus.present),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.eligibleDays, 14);
      expect(result.lopDays, 0);
      expect(result.basePay, closeTo(30000 * 14 / 31, 1e-9));
      // Marks before joining are ignored, so they cannot pad the counts.
      expect(result.countOf(AttendanceStatus.present), 14);
      expect(result.notMarkedDays, 0);
    });

    test('a leaver on the 10th is pro-rated to 10 eligible days', () {
      final worker = _worker(exitDate: DateTime(2026, 10, 10));
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: worker,
        wages: [_wage(30000)],
        entries: _fill(_oct, AttendanceStatus.present),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.eligibleDays, 10);
      expect(result.basePay, closeTo(30000 * 10 / 31, 1e-9));
      expect(result.countOf(AttendanceStatus.present), 10);
    });
  });

  group('monthly - mid-cycle raise', () {
    test('two salary segments are each pro-rated against their own rate', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [
          _wage(30000, to: DateTime(2026, 10, 10)),
          _wage(31000, from: DateTime(2026, 10, 11)),
        ],
        entries: _fill(_oct, AttendanceStatus.present),
        cycle: _oct,
        holidays: const [],
      );

      expect(
        result.basePay,
        closeTo(30000 * 10 / 31 + 31000 * 21 / 31, 1e-9),
      );
      // Display rate is the one in force on the last employed day.
      expect(result.perDay, closeTo(31000 / 31, 1e-9));
    });

    test('loss of pay is charged to the segment it fell in', () {
      // One absence in each segment: the cheap days and the dear ones.
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [
          _wage(30000, to: DateTime(2026, 10, 10)),
          _wage(31000, from: DateTime(2026, 10, 11)),
        ],
        entries: _fill(
          _oct,
          AttendanceStatus.present,
          overridesByDay: const {
            5: AttendanceStatus.absent,
            20: AttendanceStatus.absent,
          },
        ),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.lopDays, 2);
      expect(
        result.basePay,
        closeTo(30000 * 9 / 31 + 31000 * 20 / 31, 1e-9),
      );
    });
  });

  group('monthly - overtime', () {
    test('overtime pays day rate over 8 hours at the multiplier', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [_wage(31000)], // 31 days -> 1000/day -> 125/hr -> 187.50 OT
        entries: _octDays([3, 4], AttendanceStatus.present, otHours: 5),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.otHours, 10);
      expect(result.perDay, closeTo(1000, 1e-9));
      expect(result.otPay, closeTo(10 * 1000 / 8 * 1.5, 1e-9));
      expect(result.otPay, closeTo(1875, 1e-9));
    });

    test('a non-default multiplier flows through', () {
      final result = const PayrollCalculator(
        settings: BusinessSettings(otMultiplier: 2),
      ).compute(
        worker: _worker(),
        wages: [_wage(31000)],
        entries: _octDays([3], AttendanceStatus.present, otHours: 4),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.otPay, closeTo(4 * 1000 / 8 * 2, 1e-9));
    });

    test('overtime after a raise is priced at the later salary', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [
          _wage(31000, to: DateTime(2026, 10, 10)),
          _wage(62000, from: DateTime(2026, 10, 11)),
        ],
        entries: [
          _entry(DateTime(2026, 10, 5), AttendanceStatus.present, otHours: 2),
          _entry(DateTime(2026, 10, 20), AttendanceStatus.present, otHours: 2),
        ],
        cycle: _oct,
        holidays: const [],
      );

      expect(
        result.otPay,
        closeTo(2 * 1000 / 8 * 1.5 + 2 * 2000 / 8 * 1.5, 1e-9),
      );
    });
  });

  group('daily - accumulation', () {
    test('mixed P / HD / A / DS accumulates payable units', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(500, type: WageType.daily)],
        entries: [
          ..._octDays([1, 2, 3, 5, 6, 7, 8, 9, 12, 13], AttendanceStatus.present),
          ..._octDays([14, 15], AttendanceStatus.halfDay),
          ..._octDays([16, 19, 20], AttendanceStatus.absent),
          ..._octDays([21], AttendanceStatus.doubleShift),
        ],
        cycle: _oct,
        holidays: const [],
      );

      // 10 + (2 * 0.5) + 0 + 2 = 13 payable days.
      expect(result.basePay, closeTo(13 * 500, 1e-9));
      expect(result.lopDays, 0, reason: 'daily workers never carry LOP');
      expect(result.perDay, 500);
      expect(result.countOf(AttendanceStatus.doubleShift), 1);
      expect(result.workedDays, closeTo(10 + 1 + 0 + 2, 1e-9));
    });

    test('paid leave pays a daily worker a full day', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(500, type: WageType.daily)],
        entries: _octDays([1, 2], AttendanceStatus.paidLeave),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.basePay, closeTo(1000, 1e-9));
      expect(result.lopDays, 0);
    });

    test('unpaid leave pays a daily worker nothing', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(500, type: WageType.daily)],
        entries: _octDays([1, 2], AttendanceStatus.unpaidLeave),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.basePay, 0);
    });

    test('each day uses the rate effective on its own date', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [
          _wage(500, type: WageType.daily, to: DateTime(2026, 10, 10)),
          _wage(600, type: WageType.daily, from: DateTime(2026, 10, 11)),
        ],
        entries: [
          ..._octDays([5, 6], AttendanceStatus.present),
          ..._octDays([20], AttendanceStatus.present),
          ..._octDays([21], AttendanceStatus.halfDay),
        ],
        cycle: _oct,
        holidays: const [],
      );

      expect(result.basePay, closeTo(2 * 500 + 600 + 0.5 * 600, 1e-9));
      expect(result.perDay, 600, reason: 'display rate is the latest one');
    });

    test('overtime uses the hourly rate stored on that date\'s wage', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [
          _wage(500,
              type: WageType.daily,
              to: DateTime(2026, 10, 10),
              otHourlyRate: 80),
          _wage(600,
              type: WageType.daily,
              from: DateTime(2026, 10, 11),
              otHourlyRate: 100),
        ],
        entries: [
          _entry(DateTime(2026, 10, 5), AttendanceStatus.present, otHours: 3),
          _entry(DateTime(2026, 10, 20), AttendanceStatus.present, otHours: 2),
        ],
        cycle: _oct,
        holidays: const [],
      );

      expect(result.otHours, 5);
      expect(result.otPay, closeTo(3 * 80 + 2 * 100, 1e-9));
    });

    test('without a stored hourly rate, overtime derives it from the day wage',
        () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(800, type: WageType.daily)],
        entries: _octDays([5], AttendanceStatus.present, otHours: 2),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.otPay, closeTo(2 * 800 / 8 * 1.5, 1e-9));
    });

    test('overtime is payable on a holiday, which is not a status choice', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(500, type: WageType.daily, otHourlyRate: 90)],
        entries: _octDays([2], AttendanceStatus.holiday, otHours: 4),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.basePay, 0);
      expect(result.otPay, closeTo(360, 1e-9));
    });
  });

  group('daily - weekly off policy', () {
    final entries = _octDays([4, 11, 18, 25], AttendanceStatus.weeklyOff);

    test('unpaid by default', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(500, type: WageType.daily)],
        entries: entries,
        cycle: _oct,
        holidays: const [],
      );

      expect(result.basePay, 0);
      expect(result.countOf(AttendanceStatus.weeklyOff), 4);
    });

    test('paid as a full day when dailyWageWeeklyOffPaid is on', () {
      final result = const PayrollCalculator(
        settings: BusinessSettings(dailyWageWeeklyOffPaid: true),
      ).compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(500, type: WageType.daily)],
        entries: entries,
        cycle: _oct,
        holidays: const [],
      );

      expect(result.basePay, closeTo(4 * 500, 1e-9));
    });

    test('the override never touches a declared holiday', () {
      final result = const PayrollCalculator(
        settings: BusinessSettings(dailyWageWeeklyOffPaid: true),
      ).compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(500, type: WageType.daily)],
        entries: _octDays([2], AttendanceStatus.holiday),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.basePay, 0);
    });
  });

  group('unmarked days', () {
    test('21 unmarked days of 31 cost a monthly worker nothing', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [_wage(30000)],
        entries: _octDays(
          const [1, 2, 3, 5, 6, 7, 8, 9, 12, 13],
          AttendanceStatus.present,
        ),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.eligibleDays, 31);
      expect(result.notMarkedDays, 21);
      expect(result.lopDays, 0);
      expect(result.basePay, 30000.0,
          reason: 'silence is not absence - nothing may be docked');
    });

    test('unmarked days earn a daily worker nothing either', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(500, type: WageType.daily)],
        entries: _octDays(const [1, 2], AttendanceStatus.present),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.notMarkedDays, 29);
      expect(result.basePay, closeTo(1000, 1e-9));
    });
  });

  group('sandwich rule', () {
    // 3 Oct absent, 4 Oct (Sunday) weekly off, 5 Oct absent.
    final sandwiched = [
      ..._octDays([3, 5], AttendanceStatus.absent),
      ..._octDays([4], AttendanceStatus.weeklyOff),
    ];

    test('off by default, so the weekly off stays paid', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [_wage(31000)],
        entries: sandwiched,
        cycle: _oct,
        holidays: const [],
      );

      expect(result.lopDays, 2);
      expect(result.basePay, closeTo(31000 - 2 * 1000, 1e-9));
    });

    test('on, the sandwiched weekly off becomes unpaid', () {
      final result = const PayrollCalculator(
        settings: BusinessSettings(sandwichRule: true),
      ).compute(
        worker: _worker(),
        wages: [_wage(31000)],
        entries: sandwiched,
        cycle: _oct,
        holidays: const [],
      );

      expect(result.lopDays, 3);
      expect(result.basePay, closeTo(31000 - 3 * 1000, 1e-9));
      // The off-day is still reported as a weekly off; only the money moves.
      expect(result.countOf(AttendanceStatus.weeklyOff), 1);
    });

    test('a block of consecutive off-days is voided as one', () {
      final result = const PayrollCalculator(
        settings: BusinessSettings(sandwichRule: true),
      ).compute(
        worker: _worker(),
        wages: [_wage(31000)],
        entries: [
          ..._octDays([10, 13], AttendanceStatus.absent),
          ..._octDays([11], AttendanceStatus.weeklyOff),
          ..._octDays([12], AttendanceStatus.holiday),
        ],
        cycle: _oct,
        holidays: const [],
      );

      expect(result.lopDays, 4); // 2 absents + the whole 2-day block
    });

    test('an off-day absent on only one side stays paid', () {
      final result = const PayrollCalculator(
        settings: BusinessSettings(sandwichRule: true),
      ).compute(
        worker: _worker(),
        wages: [_wage(31000)],
        entries: [
          ..._octDays([3], AttendanceStatus.absent),
          ..._octDays([4], AttendanceStatus.weeklyOff),
          ..._octDays([5], AttendanceStatus.present),
        ],
        cycle: _oct,
        holidays: const [],
      );

      expect(result.lopDays, 1);
    });

    test('unpaid leave either side also voids the off-day', () {
      final result = const PayrollCalculator(
        settings: BusinessSettings(sandwichRule: true),
      ).compute(
        worker: _worker(),
        wages: [_wage(31000)],
        entries: [
          ..._octDays([3, 5], AttendanceStatus.unpaidLeave),
          ..._octDays([4], AttendanceStatus.weeklyOff),
        ],
        cycle: _oct,
        holidays: const [],
      );

      expect(result.lopDays, 3);
    });

    test('an unmarked neighbour never voids an off-day', () {
      final result = const PayrollCalculator(
        settings: BusinessSettings(sandwichRule: true),
      ).compute(
        worker: _worker(),
        wages: [_wage(31000)],
        entries: [
          ..._octDays([3], AttendanceStatus.absent),
          ..._octDays([4], AttendanceStatus.weeklyOff),
          // 5 Oct deliberately left unmarked.
        ],
        cycle: _oct,
        holidays: const [],
      );

      expect(result.lopDays, 1);
    });

    test('a neighbour outside the cycle still counts when supplied', () {
      // 26 Sep absent, 27 Sep weekly off, 28 Sep absent - the block sits at
      // the very start of the 26th-to-25th cycle.
      final result = const PayrollCalculator(
        settings: BusinessSettings(cycleStartDay: 26, sandwichRule: true),
      ).compute(
        worker: _worker(),
        wages: [_wage(30000)],
        entries: [
          _entry(DateTime(2026, 9, 25), AttendanceStatus.absent,
              cycleKey: '2026-09'),
          _entry(DateTime(2026, 9, 26), AttendanceStatus.weeklyOff,
              cycleKey: '2026-10'),
          _entry(DateTime(2026, 9, 27), AttendanceStatus.absent,
              cycleKey: '2026-10'),
        ],
        cycle: _wageCycle,
        holidays: const [],
      );

      // 25 Sep is outside the cycle so it is not counted or paid on, but it
      // is still the day before the block.
      expect(result.countOf(AttendanceStatus.absent), 1);
      expect(result.lopDays, 2); // 27 Sep absent + 26 Sep voided
    });

    test('a sandwiched weekly off is not paid to a daily worker either', () {
      final result = const PayrollCalculator(
        settings: BusinessSettings(
          sandwichRule: true,
          dailyWageWeeklyOffPaid: true,
        ),
      ).compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(500, type: WageType.daily)],
        entries: [
          ..._octDays([3, 5], AttendanceStatus.absent),
          ..._octDays([4], AttendanceStatus.weeklyOff),
        ],
        cycle: _oct,
        holidays: const [],
      );

      expect(result.basePay, 0);
    });
  });

  group('ledger settlement', () {
    test('advances and deductions come off the net, not the gross', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [_wage(31000)],
        entries: _fill(_oct, AttendanceStatus.present).map((e) {
          return e.date.day == 2 ? e.copyWith(otHours: 8) : e;
        }).toList(),
        cycle: _oct,
        holidays: const [],
        advances: 2000,
        deductions: 500,
      );

      expect(result.basePay, 31000.0);
      expect(result.otPay, closeTo(1500, 1e-9));
      expect(result.grossPay, closeTo(32500, 1e-9));
      expect(result.advances, 2000);
      expect(result.deductions, 500);
      expect(result.netPay, closeTo(30000, 1e-9));
    });
  });

  group('empty and degenerate inputs', () {
    test('no entries at all: monthly keeps the full salary', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [_wage(30000)],
        entries: const [],
        cycle: _oct,
        holidays: const [],
      );

      expect(result.lopDays, 0);
      expect(result.basePay, 30000.0);
      expect(result.counts, isEmpty);
      expect(result.notMarkedDays, 31);
      expect(result.workedDays, 0);
    });

    test('no entries at all: daily earns nothing', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [_wage(500, type: WageType.daily)],
        entries: const [],
        cycle: _oct,
        holidays: const [],
      );

      expect(result.basePay, 0);
      expect(result.otPay, 0);
      expect(result.netPay, 0);
    });

    test('no wage covering the cycle pays 0 instead of throwing', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: const [],
        entries: _fill(_oct, AttendanceStatus.present),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.perDay, 0);
      expect(result.basePay, 0);
      expect(result.countOf(AttendanceStatus.present), 31);
    });

    test('a wage that lapsed before the cycle pays 0 for uncovered days', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [_wage(30000, to: DateTime(2026, 10, 10))],
        entries: _fill(_oct, AttendanceStatus.present),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.basePay, closeTo(30000 * 10 / 31, 1e-9));
      expect(result.perDay, 0);
    });

    test('a worker who exited before the cycle started earns nothing', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(exitDate: DateTime(2026, 9, 15)),
        wages: [_wage(30000)],
        entries: _fill(_oct, AttendanceStatus.present),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.eligibleDays, 0);
      expect(result.counts, isEmpty);
      expect(result.notMarkedDays, 0);
      expect(result.perDay, 0);
      expect(result.basePay, 0);
      expect(result.netPay, 0);
    });

    test('a worker who joins after the cycle ends earns nothing', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(joiningDate: DateTime(2026, 11, 3)),
        wages: [_wage(30000, from: DateTime(2026, 11, 3))],
        entries: _fill(_oct, AttendanceStatus.present),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.eligibleDays, 0);
      expect(result.basePay, 0);
    });

    test('wages of the other wage type are ignored', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(type: WageType.daily),
        wages: [
          _wage(30000), // a stale monthly rate
          _wage(500, type: WageType.daily),
        ],
        entries: _octDays([1], AttendanceStatus.present),
        cycle: _oct,
        holidays: const [],
      );

      expect(result.perDay, 500);
      expect(result.basePay, closeTo(500, 1e-9));
    });

    test('a workingDays divisor of zero does not produce NaN', () {
      final allOff = const PayrollCalculator(
        settings: BusinessSettings(
          salaryDivisor: SalaryDivisor.workingDays,
          weeklyOffDays: [1, 2, 3, 4, 5, 6, 7],
        ),
      ).compute(
        worker: _worker(),
        wages: [_wage(30000)],
        entries: _fill(_oct, AttendanceStatus.present),
        cycle: _oct,
        holidays: const [],
      );

      expect(allOff.perDay, 0);
      expect(allOff.basePay, 0);
      expect(allOff.netPay.isNaN, isFalse);
    });

    test('result identity carries the cycle key and worker id', () {
      final result = const PayrollCalculator(settings: BusinessSettings())
          .compute(
        worker: _worker(),
        wages: [_wage(30000)],
        entries: const [],
        cycle: _oct,
        holidays: const [],
      );

      expect(result.workerId, 'w1');
      expect(result.cycleKey, '2026-10');
      expect(result.id, 'w1_2026-10');
      expect(result.wageType, WageType.monthly);
    });
  });
}
