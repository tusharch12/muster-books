import '../core/attendance_cycle.dart';
import '../core/enums.dart';
import '../models/attendance_entry.dart';
import '../models/business_settings.dart';
import '../models/payroll_result.dart';
import '../models/wage.dart';
import '../models/worker.dart';

/// Turns one worker's attendance for one cycle into money.
///
/// Two calculators live behind one entry point, picked by [Worker.wageType]:
///
///  * [WageType.monthly] is a *deduction* model. The worker starts from a full
///    salary for the days they were employed and loses
///    [AttendanceStatus.lopUnitsMonthly] for each marked day.
///  * [WageType.daily] is an *accumulation* model. The worker earns
///    [AttendanceStatus.payableUnitsDaily] for each marked day and nothing
///    for days that were never marked.
///
/// Neither path hard-codes status names in the pay arithmetic - the numeric
/// fields on [AttendanceStatus] are the contract. The two places a status is
/// named at all are policy switches that genuinely are about specific
/// statuses: the sandwich rule (which off-days can be voided, and which marks
/// void them) and `dailyWageWeeklyOffPaid`.
///
/// Rates are always resolved *per date* through [Wage.coversDate], never from
/// "the worker's current wage". A mid-cycle raise therefore pays out as two
/// pro-rated segments rather than retroactively repricing the whole cycle.
class PayrollCalculator {
  const PayrollCalculator({required this.settings});

  final BusinessSettings settings;

  /// Standard hours in one shift. Monthly overtime is derived from the day
  /// rate against this, since monthly wages carry no explicit hourly rate.
  static const double hoursPerShift = 8;

  PayrollResult compute({
    required Worker worker,
    required List<Wage> wages,
    required List<AttendanceEntry> entries,
    required AttendanceCycle cycle,
    required List<Holiday> holidays,
    double advances = 0,
    double deductions = 0,
  }) {
    final eligibleDays =
        cycle.eligibleDays(from: worker.joiningDate, to: worker.exitDate);

    // The employed slice of the cycle. Contiguous by construction, so the
    // mid-cycle joiner and the mid-cycle leaver need no special case.
    final employedDates = cycle.days
        .where((d) => worker.isEmployedOn(d))
        .toList(growable: false);

    // Every entry handed to us, keyed by day. Used only to look at the days
    // *either side* of an off-day block, which may sit outside the cycle.
    final allByKey = <String, AttendanceEntry>{};
    for (final e in entries) {
      if (e.workerId.isNotEmpty && e.workerId != worker.id) continue;
      allByKey[dateKeyOf(e.date)] = e;
    }

    // Entries that actually count: inside the cycle and inside employment.
    // A mark outside either is data we refuse to pay on rather than trust.
    final marked = <String, AttendanceEntry>{};
    for (final d in employedDates) {
      final key = dateKeyOf(d);
      final e = allByKey[key];
      if (e != null) marked[key] = e;
    }

    final counts = <AttendanceStatus, int>{};
    var otHours = 0.0;
    for (final e in marked.values) {
      counts.update(e.status, (v) => v + 1, ifAbsent: () => 1);
      otHours += e.otHours;
    }

    final voidedOffDays = _sandwichedOffDays(
      employedDates: employedDates,
      marked: marked,
      allByKey: allByKey,
    );

    final rates = _RateTable(
      wages.where((w) => w.wageType == worker.wageType).toList(growable: false),
    );

    final body = switch (worker.wageType) {
      WageType.monthly => _monthly(
          employedDates: employedDates,
          marked: marked,
          rates: rates,
          cycle: cycle,
          holidays: holidays,
          voidedOffDays: voidedOffDays,
        ),
      WageType.daily => _daily(
          employedDates: employedDates,
          marked: marked,
          rates: rates,
          voidedOffDays: voidedOffDays,
        ),
    };

    return PayrollResult(
      workerId: worker.id,
      cycleKey: cycle.key,
      wageType: worker.wageType,
      counts: counts,
      otHours: otHours,
      eligibleDays: eligibleDays,
      perDay: body.perDay,
      lopDays: body.lopDays,
      basePay: body.basePay,
      otPay: body.otPay,
      advances: advances,
      deductions: deductions,
    );
  }

  // ---------------------------------------------------------------- monthly

  _PayBody _monthly({
    required List<DateTime> employedDates,
    required Map<String, AttendanceEntry> marked,
    required _RateTable rates,
    required AttendanceCycle cycle,
    required List<Holiday> holidays,
    required Set<String> voidedOffDays,
  }) {
    final divisor = divisorFor(cycle: cycle, holidays: holidays);

    var lopDays = 0.0;
    for (final key in marked.keys) {
      lopDays += _monthlyLopOn(key, marked[key]!, voidedOffDays);
    }

    // A raise splits the cycle into runs of consecutive days sharing one
    // salary. Each run is paid pro-rata against its own salary, and LOP is
    // charged to the run the absence actually fell in.
    //
    // Expressed as `salary * payableDays / divisor` rather than
    // `(salary / divisor) * payableDays` so that a full, fully-present cycle
    // on the calendar divisor lands on exactly the salary - the ratio is
    // literally 1.0 and no rounding error can creep in.
    var basePay = 0.0;
    var otPay = 0.0;
    for (final seg in _segments(employedDates, rates)) {
      if (divisor <= 0) continue;
      var segLop = 0.0;
      var segOt = 0.0;
      for (final d in seg.dates) {
        final key = dateKeyOf(d);
        final e = marked[key];
        if (e == null) continue;
        segLop += _monthlyLopOn(key, e, voidedOffDays);
        segOt += e.otHours;
      }
      basePay += seg.amount * (seg.dates.length - segLop) / divisor;
      otPay += segOt * _otRate(seg.amount / divisor);
    }

    // Shown, not paid with: the rate in force on the last day the worker was
    // employed in this cycle, which is the figure a payslip quotes.
    final perDay = divisor <= 0 || employedDates.isEmpty
        ? 0.0
        : rates.amountOn(employedDates.last) / divisor;

    return _PayBody(
      perDay: perDay,
      lopDays: lopDays,
      basePay: basePay,
      otPay: otPay,
    );
  }

  double _monthlyLopOn(
    String dateKey,
    AttendanceEntry entry,
    Set<String> voidedOffDays,
  ) {
    final lop = entry.status.lopUnitsMonthly;
    if (voidedOffDays.contains(dateKey) && lop < 1.0) return 1.0;
    return lop;
  }

  double _otRate(double perDay) =>
      perDay / hoursPerShift * settings.otMultiplier;

  /// Calendar days a monthly salary is spread across, per
  /// [BusinessSettings.salaryDivisor]. Exposed because the payslip screen
  /// shows it next to the per-day rate.
  int divisorFor({
    required AttendanceCycle cycle,
    required List<Holiday> holidays,
  }) =>
      switch (settings.salaryDivisor) {
        SalaryDivisor.calendar => cycle.dayCount,
        SalaryDivisor.fixed30 => 30,
        SalaryDivisor.fixed26 => 26,
        SalaryDivisor.workingDays => _workingDaysIn(cycle, holidays),
      };

  int _workingDaysIn(AttendanceCycle cycle, List<Holiday> holidays) {
    final holidayKeys = {
      for (final h in holidays)
        if (cycle.contains(h.date)) dateKeyOf(h.date),
    };
    // Counted as a set of days, not two subtractions, so a holiday that lands
    // on a weekly off is removed once rather than twice.
    return cycle.days
        .where((d) =>
            !settings.isWeeklyOff(d) && !holidayKeys.contains(dateKeyOf(d)))
        .length;
  }

  // ------------------------------------------------------------------ daily

  _PayBody _daily({
    required List<DateTime> employedDates,
    required Map<String, AttendanceEntry> marked,
    required _RateTable rates,
    required Set<String> voidedOffDays,
  }) {
    var basePay = 0.0;
    var otPay = 0.0;

    for (final d in employedDates) {
      final key = dateKeyOf(d);
      final e = marked[key];
      if (e == null) continue; // Unmarked earns nothing; it never costs.

      final dayWage = rates.amountOn(d);
      basePay += _dailyPayableUnits(e.status, voidedOffDays.contains(key)) *
          dayWage;

      if (e.otHours != 0) {
        otPay += e.otHours * (rates.otHourlyRateOn(d) ?? _otRate(dayWage));
      }
    }

    final perDay =
        employedDates.isEmpty ? 0.0 : rates.amountOn(employedDates.last);

    // A daily worker is paid for what they did, so there is nothing to dock.
    return _PayBody(
      perDay: perDay,
      lopDays: 0,
      basePay: basePay,
      otPay: otPay,
    );
  }

  double _dailyPayableUnits(AttendanceStatus status, bool voided) {
    if (status == AttendanceStatus.weeklyOff &&
        settings.dailyWageWeeklyOffPaid &&
        !voided) {
      return 1.0;
    }
    return status.payableUnitsDaily;
  }

  // --------------------------------------------------------------- sandwich

  /// Off-days the sandwich rule voids.
  ///
  /// A run of consecutive weekly-off / holiday marks is treated as one block:
  /// if the worker was absent or on unpaid leave on the day before *and* the
  /// day after the whole block, every day in it becomes unpaid. A single day
  /// is just a block of length one.
  ///
  /// Only *marked* days take part, on both sides of the test. An unmarked day
  /// is unknown, and inferring either an off-day or an absence from silence
  /// would turn a forgotten mark into a deduction.
  Set<String> _sandwichedOffDays({
    required List<DateTime> employedDates,
    required Map<String, AttendanceEntry> marked,
    required Map<String, AttendanceEntry> allByKey,
  }) {
    if (!settings.sandwichRule) return const {};

    final voided = <String>{};
    var i = 0;
    while (i < employedDates.length) {
      if (!_isOffStatus(marked[dateKeyOf(employedDates[i])]?.status)) {
        i++;
        continue;
      }
      var j = i;
      while (j + 1 < employedDates.length &&
          _isOffStatus(marked[dateKeyOf(employedDates[j + 1])]?.status)) {
        j++;
      }

      final before = allByKey[dateKeyOf(_shiftDays(employedDates[i], -1))];
      final after = allByKey[dateKeyOf(_shiftDays(employedDates[j], 1))];
      if (_voidsAnOffDay(before?.status) && _voidsAnOffDay(after?.status)) {
        for (var k = i; k <= j; k++) {
          voided.add(dateKeyOf(employedDates[k]));
        }
      }
      i = j + 1;
    }
    return voided;
  }

  static bool _isOffStatus(AttendanceStatus? s) =>
      s == AttendanceStatus.weeklyOff || s == AttendanceStatus.holiday;

  static bool _voidsAnOffDay(AttendanceStatus? s) =>
      s == AttendanceStatus.absent || s == AttendanceStatus.unpaidLeave;
}

/// Date arithmetic through the constructor rather than [Duration], so a
/// daylight-saving shift cannot land us on the wrong calendar day.
DateTime _shiftDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

class _PayBody {
  const _PayBody({
    required this.perDay,
    required this.lopDays,
    required this.basePay,
    required this.otPay,
  });

  final double perDay;
  final double lopDays;
  final double basePay;
  final double otPay;
}

/// A run of consecutive days paid at one rate.
class _Segment {
  _Segment(this.amount) : dates = <DateTime>[];

  final double amount;
  final List<DateTime> dates;
}

List<_Segment> _segments(List<DateTime> dates, _RateTable rates) {
  final out = <_Segment>[];
  for (final d in dates) {
    final amount = rates.amountOn(d);
    if (out.isEmpty || out.last.amount != amount) out.add(_Segment(amount));
    out.last.dates.add(d);
  }
  return out;
}

/// Resolves the rate in force on a given date.
///
/// Wages are append-only and may overlap if a rate was closed sloppily, so
/// the most recently started rate covering a date wins. A date no rate covers
/// is worth 0 rather than an exception: a payroll screen that throws on
/// incomplete data is worse than one that visibly pays nothing.
class _RateTable {
  _RateTable(List<Wage> wages)
      : _wages = wages.toList()
          ..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));

  final List<Wage> _wages;

  Wage? wageOn(DateTime date) {
    for (final w in _wages) {
      if (w.coversDate(date)) return w;
    }
    return null;
  }

  double amountOn(DateTime date) => wageOn(date)?.amount ?? 0;

  double? otHourlyRateOn(DateTime date) => wageOn(date)?.otHourlyRate;
}
