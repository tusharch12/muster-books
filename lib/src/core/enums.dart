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
/// One convention holds across every account: a **positive balance means the
/// party owes the business**, and a negative balance means the business owes
/// the party. A worker who has taken an advance is positive; a supplier with
/// an unpaid bill is negative. Only the sentence shown on screen changes
/// between them, never the arithmetic.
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

/// Kinds of ledger entry.
///
/// Direction is deliberately **not** a property of the type, because two of
/// these move the balance opposite ways depending on who the account belongs
/// to. Paying a worker settles what they owe us; paying a supplier settles
/// what we owe them. A single `defaultDirection` field would have to be wrong
/// for one of those cases, and anything trusting it would quietly show the
/// wrong sign. Use [directionFor].
enum LedgerEntryType {
  advance('advance', 'Advance given'),
  fine('fine', 'Fine'),
  deduction('deduction', 'Deduction'),
  payment('payment', 'Payment'),
  bill('bill', 'Bill received'),
  credit('credit', 'Credit note');

  const LedgerEntryType(this.code, this.label);

  final String code;
  final String label;

  static LedgerEntryType fromCode(String code) =>
      LedgerEntryType.values.firstWhere((t) => t.code == code);

  /// Which way this entry moves the balance for [party], under the single
  /// convention that a positive balance means the party owes the business.
  ///
  ///  * An advance, fine or deduction always increases what a party owes us.
  ///  * A bill received means we owe them, so it goes the other way.
  ///  * **Payment depends on the party, and the direction of the cash is
  ///    opposite in the two cases.** A worker `payment` records cash the
  ///    *worker hands back* to settle an advance, which reduces what they
  ///    owe us. A supplier `payment` records cash *we hand them*, which
  ///    reduces what we owe. Same entry type, opposite real-world
  ///    transaction - that is precisely why this cannot be one fixed
  ///    direction. Any code that reads a worker's ledger must treat
  ///    `payment` as money coming in, not going out - see the bug this
  ///    caused once in `lib/src/providers/real_payroll_source.dart`.
  ///  * A credit note reduces what we owe, so it moves toward positive.
  ///
  /// Structured as a switch on [this] whose every arm itself switches on
  /// [party] with no `default` - deliberately, so this cannot compile by
  /// accident. Today `advance`/`fine`/`deduction`/`bill`/`credit` happen to
  /// answer the same way for both known party types and only `payment`
  /// differs, but that is a coincidence of there being exactly two party
  /// types, not a property of the entry type. The moment a third
  /// [LedgerPartyType] value exists, every inner switch below fails to
  /// compile until it has been told explicitly what that party type does -
  /// there is no silent fallback to "whatever supplier does", which is
  /// exactly the shape of bug `defaultDirection` was.
  LedgerDirection directionFor(LedgerPartyType party) => switch (this) {
        advance => switch (party) {
            LedgerPartyType.worker => LedgerDirection.debit,
            LedgerPartyType.supplier => LedgerDirection.debit,
          },
        fine => switch (party) {
            LedgerPartyType.worker => LedgerDirection.debit,
            LedgerPartyType.supplier => LedgerDirection.debit,
          },
        deduction => switch (party) {
            LedgerPartyType.worker => LedgerDirection.debit,
            LedgerPartyType.supplier => LedgerDirection.debit,
          },
        payment => switch (party) {
            LedgerPartyType.worker => LedgerDirection.credit,
            LedgerPartyType.supplier => LedgerDirection.debit,
          },
        bill => switch (party) {
            LedgerPartyType.worker => LedgerDirection.credit,
            LedgerPartyType.supplier => LedgerDirection.credit,
          },
        credit => switch (party) {
            LedgerPartyType.worker => LedgerDirection.debit,
            LedgerPartyType.supplier => LedgerDirection.debit,
          },
      };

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
