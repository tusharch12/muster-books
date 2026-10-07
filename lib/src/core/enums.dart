/// Which payroll calculator a worker is paid by.
///
/// The attendance record is identical for both. Only the end-of-cycle
/// calculation differs: [monthly] is a deduction model (full salary minus
/// loss of pay), [daily] is an accumulation model (sum of what was earned).
enum WageType {
  monthly('monthly', 'Monthly salary'),
  daily('daily', 'Daily wage');

  const WageType(this.code, this.label);

  final String code;
  final String label;

  static WageType fromCode(String code) =>
      WageType.values.firstWhere((w) => w.code == code);
}

/// A single day's attendance mark.
///
/// The three numeric fields are the whole contract between the attendance
/// screen and the two payroll calculators. They encode the status table from
/// the spec, so the calculators never hard-code status names:
///
///  * [workedDays]        - for reports and the muster roll ("days worked")
///  * [lopUnitsMonthly]   - days of loss of pay, monthly workers only
///  * [payableUnitsDaily] - days of wage earned, daily workers only
///
/// Overtime is deliberately not a status. It is an `otHours` field on the
/// record and may sit on top of any status, including [holiday].
enum AttendanceStatus {
  present('P', 'Present', 1.0, 0.0, 1.0),
  halfDay('HD', 'Half day', 0.5, 0.5, 0.5),
  absent('A', 'Absent', 0.0, 1.0, 0.0),
  paidLeave('PL', 'Paid leave', 0.0, 0.0, 1.0),
  unpaidLeave('UL', 'Unpaid leave', 0.0, 1.0, 0.0),
  weeklyOff('WO', 'Weekly off', 0.0, 0.0, 0.0),
  holiday('HOL', 'Holiday', 0.0, 0.0, 0.0),
  doubleShift('DS', 'Double shift', 2.0, 0.0, 2.0);

  const AttendanceStatus(
    this.code,
    this.label,
    this.workedDays,
    this.lopUnitsMonthly,
    this.payableUnitsDaily,
  );

  final String code;
  final String label;
  final double workedDays;
  final double lopUnitsMonthly;
  final double payableUnitsDaily;

  static AttendanceStatus fromCode(String code) =>
      AttendanceStatus.values.firstWhere((s) => s.code == code);

  /// Statuses the owner can pick for a worker on the Today screen.
  /// [doubleShift] is hidden for monthly workers - they get overtime instead.
  static List<AttendanceStatus> selectableFor(WageType type) => [
        present,
        halfDay,
        absent,
        paidLeave,
        unpaidLeave,
        weeklyOff,
        holiday,
        if (type == WageType.daily) doubleShift,
      ];

  /// True when this status means the worker actually turned up.
  bool get isWorked => workedDays > 0;
}

/// Direction an entry moves a ledger balance.
///
/// A positive balance means different things either side of [LedgerPartyType]:
/// for a worker it is money they owe the business (advances taken); for a
/// supplier it is money the business owes them. Same mechanism, opposite
/// real-world meaning - which is a labelling concern, not a data one.
enum LedgerDirection {
  debit('debit'),
  credit('credit');

  const LedgerDirection(this.code);

  final String code;

  static LedgerDirection fromCode(String code) =>
      LedgerDirection.values.firstWhere((d) => d.code == code);
}

/// Who a ledger account belongs to. Attendance payouts use [worker] today;
/// the supplier-accounts feature reuses the same engine with [supplier].
enum LedgerPartyType {
  worker('worker'),
  supplier('supplier');

  const LedgerPartyType(this.code);

  final String code;

  static LedgerPartyType fromCode(String code) =>
      LedgerPartyType.values.firstWhere((p) => p.code == code);
}

/// Kinds of ledger entry, and which way each moves the balance by default.
enum LedgerEntryType {
  advance('advance', 'Advance given', LedgerDirection.debit),
  fine('fine', 'Fine', LedgerDirection.debit),
  deduction('deduction', 'Deduction', LedgerDirection.debit),
  payment('payment', 'Payment', LedgerDirection.debit),
  bill('bill', 'Bill received', LedgerDirection.credit),
  credit('credit', 'Credit note', LedgerDirection.credit);

  const LedgerEntryType(this.code, this.label, this.defaultDirection);

  final String code;
  final String label;
  final LedgerDirection defaultDirection;

  static LedgerEntryType fromCode(String code) =>
      LedgerEntryType.values.firstWhere((t) => t.code == code);

  static List<LedgerEntryType> forParty(LedgerPartyType party) =>
      switch (party) {
        LedgerPartyType.worker => [advance, fine, deduction, payment],
        LedgerPartyType.supplier => [bill, payment, credit],
      };
}

/// How the per-day value of a monthly salary is derived.
enum SalaryDivisor {
  calendar('calendar', 'Calendar days in month'),
  fixed30('fixed30', 'Fixed 30 days'),
  fixed26('fixed26', 'Fixed 26 days'),
  workingDays('workingDays', 'Actual working days');

  const SalaryDivisor(this.code, this.label);

  final String code;
  final String label;

  static SalaryDivisor fromCode(String code) =>
      SalaryDivisor.values.firstWhere((d) => d.code == code);
}
