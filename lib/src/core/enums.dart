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
/// the supplier-accounts feature reuses the same engine with [supplier]; and
/// confirmed customer billing reuses it a third time with [customer].
///
/// Every exhaustive switch over this enum in [LedgerEntryType] - `directionFor`
/// and `forParty` - had to be told explicitly what [customer] means before it
/// would compile again. That is not busywork: see `directionFor`'s doc
/// comment for the worked-through reasoning, in particular the three-way
/// divergence on `payment`, which is exactly the class of bug this enum's
/// exhaustive-switch pattern exists to catch at compile time instead of in
/// production.
enum LedgerPartyType {
  worker('worker'),
  supplier('supplier'),
  customer('customer');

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
  ///    [forParty] never offers these three to a [LedgerPartyType.customer]
  ///    account, so their customer arm below is unreachable in practice -
  ///    it exists only because this switch must answer for every party, and
  ///    it keeps the same debit direction as the other two party types so
  ///    there is nothing surprising if it is ever read anyway.
  ///  * **A bill is "a charge posted to this account", and which way that
  ///    moves the balance depends on who is being charged, not on the word
  ///    "bill".** A bill *received* from a supplier means we owe them more,
  ///    which is a credit (the balance moves negative). A bill *raised on* a
  ///    customer - a sales invoice - means they owe us more, which is a
  ///    debit: the **same** direction as an advance, because both describe
  ///    the business being owed more. `bill` is therefore party-dependent
  ///    the moment [LedgerPartyType.customer] exists, which is new - before
  ///    now every party that could receive a `bill` entry (just [worker] and
  ///    [supplier]) happened to owe the business less when billed, so the
  ///    direction looked fixed. It never was; there was just no party yet
  ///    that proved it.
  ///  * **Payment depends on the party, and the direction of the cash is
  ///    opposite in the two cases.** A worker `payment` records cash the
  ///    *worker hands back* to settle an advance, which reduces what they
  ///    owe us. A supplier `payment` records cash *we hand them*, which
  ///    reduces what we owe. Same entry type, opposite real-world
  ///    transaction - that is precisely why this cannot be one fixed
  ///    direction. Any code that reads a worker's ledger must treat
  ///    `payment` as money coming in, not going out - see the bug this
  ///    caused once in `lib/src/providers/real_payroll_source.dart`.
  ///
  ///    A customer `payment` records cash the *customer hands us* to settle
  ///    an invoice - money coming in, exactly like a worker repaying an
  ///    advance - so **customer `payment` is the same direction as worker
  ///    `payment` (both credit) and the opposite of supplier `payment`
  ///    (debit)**. That is a genuine three-way divergence on one entry type,
  ///    not a two-way one, and it is exactly the shape of bug
  ///    `defaultDirection` used to be: a single fixed answer that is right
  ///    for some parties and silently wrong for others. Pinned in
  ///    `test/ledger_sign_test.dart`.
  ///  * A credit note reduces what is owed, so it is the mirror of `bill`:
  ///    received from a supplier it reduces what we owe them (debit, moves
  ///    the negative balance toward zero); issued to a customer it reduces
  ///    what they owe us (credit, moves the positive balance toward zero).
  ///    Same reasoning as `bill`, opposite entries.
  ///
  /// Structured as a switch on [this] whose every arm itself switches on
  /// [party] with no `default` - deliberately, so this cannot compile by
  /// accident. Before [LedgerPartyType.customer] existed,
  /// `advance`/`fine`/`deduction`/`bill`/`credit` happened to answer the same
  /// way for both known party types and only `payment` differed, but that was
  /// a coincidence of there being exactly two party types, not a property of
  /// the entry type - adding `customer` is the proof: `bill` and `credit`
  /// turn out to be party-dependent too, and only the compiler error on every
  /// inner switch below forced that to be decided explicitly instead of
  /// discovered on a customer's statement. There is no silent fallback to
  /// "whatever supplier does", which is exactly the shape of bug
  /// `defaultDirection` was.
  LedgerDirection directionFor(LedgerPartyType party) => switch (this) {
        advance => switch (party) {
            LedgerPartyType.worker => LedgerDirection.debit,
            LedgerPartyType.supplier => LedgerDirection.debit,
            LedgerPartyType.customer => LedgerDirection.debit,
          },
        fine => switch (party) {
            LedgerPartyType.worker => LedgerDirection.debit,
            LedgerPartyType.supplier => LedgerDirection.debit,
            LedgerPartyType.customer => LedgerDirection.debit,
          },
        deduction => switch (party) {
            LedgerPartyType.worker => LedgerDirection.debit,
            LedgerPartyType.supplier => LedgerDirection.debit,
            LedgerPartyType.customer => LedgerDirection.debit,
          },
        payment => switch (party) {
            LedgerPartyType.worker => LedgerDirection.credit,
            LedgerPartyType.supplier => LedgerDirection.debit,
            LedgerPartyType.customer => LedgerDirection.credit,
          },
        bill => switch (party) {
            LedgerPartyType.worker => LedgerDirection.credit,
            LedgerPartyType.supplier => LedgerDirection.credit,
            LedgerPartyType.customer => LedgerDirection.debit,
          },
        credit => switch (party) {
            LedgerPartyType.worker => LedgerDirection.debit,
            LedgerPartyType.supplier => LedgerDirection.debit,
            LedgerPartyType.customer => LedgerDirection.credit,
          },
      };

  /// Which entry types a given party's account may use.
  ///
  /// [LedgerPartyType.customer] reuses [bill] rather than a separate
  /// "invoice" entry type - "a charge posted to this account" already
  /// describes a sales invoice to a customer exactly as well as a purchase
  /// bill from a supplier. The distinction between "I billed them" and "they
  /// billed me" is carried entirely by [LedgerPartyType] and resolved through
  /// [directionFor], not by a second enum value that would just duplicate
  /// that information under a different name.
  static List<LedgerEntryType> forParty(LedgerPartyType party) =>
      switch (party) {
        LedgerPartyType.worker => [advance, fine, deduction, payment],
        LedgerPartyType.supplier => [bill, payment, credit],
        LedgerPartyType.customer => [bill, payment, credit],
      };
}

/// How money physically moved on a ledger payment or bill.
///
/// Structured rather than free text, on the owner's explicit request, because
/// a shop owner's real question is "how much did I receive by UPI this
/// month" against a bank statement - a question a sentence inside
/// [LedgerEntry.note] cannot answer reliably ("UPI 500 from Ramesh" and "paid
/// by Ramesh, UPI" do not group together without a human reading every row).
/// [LedgerEntry.note] still exists alongside this for the free-text
/// reference a mode cannot carry - a transaction id, a cheque number, a
/// reason.
///
/// Nullable on [LedgerEntry] because only `payment` (and, now, `bill`,
/// `credit`) entries have a real-world payment mode; an advance, a fine or a
/// deduction never involved physical money moving in a particular way at the
/// time it was recorded, so forcing a mode on them would mean inventing one.
enum PaymentMode {
  cash('cash', 'Cash'),
  upi('upi', 'UPI'),
  bank('bank', 'Bank transfer'),
  cheque('cheque', 'Cheque');

  const PaymentMode(this.code, this.label);

  final String code;
  final String label;

  /// Resolves a stored [code], **throwing** on anything unrecognised.
  ///
  /// This is the opposite failure mode from [Role.fromCode] on purpose. A
  /// role fails closed because guessing wrong there can expose payroll to the
  /// wrong person. A payment mode has no access-control consequence - it is a
  /// reconciliation label - so the dangerous failure here is the quiet one: a
  /// corrupt or future `code` silently miscategorised as, say, `cash` would
  /// misstate the "received by UPI this month" total the field exists to
  /// support, and nobody would notice until the bank statement did not match.
  /// Throwing surfaces that loudly, the same way the other `fromCode` helpers
  /// in this file that are not security-sensitive already do.
  static PaymentMode fromCode(String code) =>
      PaymentMode.values.firstWhere((m) => m.code == code);
}

/// How a discount figure is read - a flat rupee amount, or a percentage of
/// whatever it is applied against.
///
/// Shared by `BillLineItem.discount` and `Bill.discount` (see
/// `lib/src/core/discount.dart`'s `Discount` class, which pairs this with
/// the numeric value). Both levels get both forms on the owner's explicit
/// instruction superseding the original locked decision in §2.2 of
/// `docs/billing-requirements.md`, which had ruled percentage out
/// everywhere specifically to avoid a tax-consequence ambiguity - that
/// ambiguity is now closed a different way: GST is computed from
/// `subtotalAfterDiscount` (see `Bill`'s class doc comment), so a
/// percentage discount no longer leaves tax to be guessed at.
enum DiscountType {
  flat('flat', 'Flat amount'),
  percent('percent', 'Percentage');

  const DiscountType(this.code, this.label);

  final String code;
  final String label;

  static DiscountType fromCode(String code) =>
      DiscountType.values.firstWhere((t) => t.code == code);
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
