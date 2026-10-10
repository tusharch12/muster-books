/// Who may do what.
///
/// This lives in its own file rather than in `enums.dart` because it is not a
/// property of the attendance domain - it is the access-control contract, read
/// by every screen and by the security rules, and it is the one enum whose
/// shape is expected to grow (a site-supervisor role has already been
/// discussed).
///
/// ## The capability getters are the whole point
///
/// A screen asks `role.canViewWages`, never `role == Role.admin`. Two reasons:
///
///  * The question a widget wants answered is "may this person see money",
///    not "which role is this". Naming the capability instead of the role
///    means a new role is a change to this file only, and never a hunt for
///    every `== Role.admin` in the UI.
///  * Every getter switches exhaustively on `this` with no `default`, so
///    adding a value to [Role] does not compile until somebody has decided,
///    capability by capability, what the new role may do. The compiler asks
///    the permission question instead of a silent fallthrough answering it.
///
/// The matrix below was settled with the owner. It is a product decision, not
/// a default to be tuned in code.
enum Role {
  /// Does everything: marking, money, workers, policy and user management.
  admin('admin', 'Admin'),

  /// Reads attendance and the ledger, and will raise bills once billing
  /// ships. Sees no wage rate and no payout amount.
  user('user', 'User');

  const Role(this.code, this.label);

  /// Stored value. Persisted on the user document and compared by the
  /// security rules, so it must stay stable even if [label] is reworded.
  final String code;

  /// Shown on the add-user screen.
  final String label;

  /// Resolves a stored [code], **failing closed**.
  ///
  /// Unlike the other `fromCode` helpers in this package this one neither
  /// throws nor accepts a default from the caller. A role arrives from a
  /// document written by someone else, and the two failure modes either way
  /// are both unacceptable: throwing would break the session stream and lock
  /// a legitimate user out of screens they are allowed to read, and widening
  /// to [admin] on a typo would hand out the payroll. An unrecognised or
  /// missing role therefore resolves to the least-privileged role, which is
  /// exactly what a corrupt or future-dated document should get.
  static Role fromCode(String? code) => switch (code) {
        'admin' => admin,
        _ => user,
      };

  // --- The permission matrix, one getter per row ---------------------------

  /// View attendance and the muster register. Both roles: a supervisor who
  /// cannot see the register cannot do their job.
  bool get canViewAttendance => switch (this) {
        Role.admin => true,
        Role.user => true,
      };

  /// Mark attendance - and, riding on the same permission, backdate a mark
  /// and unlock a locked cycle.
  ///
  /// These three are deliberately one capability and not three. They are the
  /// same power seen from different distances: anything that writes a mark
  /// moves money at the end of the cycle, and the owner asked for one
  /// decision about who may do that. Splitting them later is additive.
  bool get canMarkAttendance => switch (this) {
        Role.admin => true,
        Role.user => false,
      };

  /// See a worker's salary or daily rate, including the wage history.
  ///
  /// Separate from [canViewPayroll] because rates are what one worker must
  /// not learn about another, independently of whether month-end totals are
  /// on screen.
  bool get canViewWages => switch (this) {
        Role.admin => true,
        Role.user => false,
      };

  /// See computed payroll: earned pay, deductions, net payable, payout
  /// amounts.
  bool get canViewPayroll => switch (this) {
        Role.admin => true,
        Role.user => false,
      };

  /// Add a worker, edit one, or record their exit.
  bool get canManageWorkers => switch (this) {
        Role.admin => true,
        Role.user => false,
      };

  /// View ledger entries and the derived balance. Both roles - knowing what a
  /// worker has already drawn is day-to-day information, not payroll.
  ///
  /// Note this is "see the ledger", not "see the wage behind it": a normal
  /// user reads advances and balances while [canViewWages] stays false.
  bool get canViewLedger => switch (this) {
        Role.admin => true,
        Role.user => true,
      };

  /// Record a **worker-ledger** entry - an advance, a fine, a deduction, or a
  /// worker's repayment. Writing to a worker's account is handing out or
  /// taking in cash against their wages, which the owner has kept
  /// admin-only.
  ///
  /// **Narrowed by the customer/billing rollout.** This getter used to read
  /// as "record a ledger entry" with no further qualification, which was
  /// fine while `worker` and `supplier` were the only party types and
  /// `canCreateBills` did nothing. Billing is now confirmed, and the owner's
  /// decision is that a normal user posts bills and payments on a customer
  /// or supplier account directly - see [canCreateBills]. If this getter
  /// still meant "the ledger" in general, those two facts would contradict
  /// each other on every customer/supplier screen. They do not, because this
  /// getter's scope is now explicitly the worker ledger only: advances,
  /// fines, deductions and a worker's own repayment. Posting to a customer or
  /// supplier account - a `bill`, a `payment`, or a `credit` entry on either
  /// of those two [LedgerPartyType]s - is governed by [canCreateBills]
  /// instead, not by this getter. A screen must pick the capability that
  /// matches the party type it is looking at; neither getter alone answers
  /// "can this person touch the ledger."
  bool get canRecordLedgerEntries => switch (this) {
        Role.admin => true,
        Role.user => false,
      };

  /// Create and post a bill, and record a payment or credit note, on a
  /// **customer or supplier** account. Does not cover the worker ledger -
  /// see [canRecordLedgerEntries] - and does not cover voiding anything -
  /// see [canVoidLedgerEntries].
  ///
  /// **This is where the `canCreateBills` / `canRecordLedgerEntries`
  /// contradiction flagged before billing was confirmed gets resolved.**
  /// Posting a bill or a payment on a customer or supplier account genuinely
  /// is "writing to the ledger" - the same sentence `canRecordLedgerEntries`
  /// uses to justify being admin-only. The owner's confirmed decision breaks
  /// that tie explicitly: a normal user posts bills and payments on
  /// customer/supplier accounts directly, with no review step, while still
  /// never touching a worker's advance/fine/deduction sheet. So this getter
  /// is widened to `true` for [Role.user] - no longer reserved - and
  /// `canRecordLedgerEntries`'s scope is narrowed in its own doc comment to
  /// match, rather than adding a same-valued third capability
  /// (`canReceivePayments`) that would always agree with this one in
  /// practice: the owner never asked for "may create a bill but may not
  /// record the payment on it", so a split capability would add surface area
  /// with no decision it actually represents. If that asymmetry is ever
  /// wanted, split it then.
  ///
  /// One caveat the Dart layer cannot fix on its own: as of this rollout,
  /// `firestore.rules` still resolves access from `request.auth.uid ==
  /// bizId` alone and has no role-aware match block, so this capability is
  /// presently enforced client-side only. See `docs/billing-discussion.md`
  /// section 3.5 for the detail; the admin-only capabilities below
  /// ([canManageUsers] etc.) carry the same caveat today and are not new risk
  /// introduced by this change.
  bool get canCreateBills => switch (this) {
        Role.admin => true,
        Role.user => true,
      };

  /// Void a posted bill or payment on a customer or supplier account, or a
  /// bill-backed [LedgerEntry] directly.
  ///
  /// **Always admin-only, with no [Role.user] case to widen later without a
  /// fresh product decision.** This sits on the same tier as
  /// [canManagePayrollPolicy] and `PayrollRepository.unlock`: voiding a
  /// posted bill or payment is the legally-weighted reversal action for
  /// billing, exactly as unlocking a cycle is for payroll, and the owner's
  /// decision for both is the same - a normal user may do the everyday
  /// action ([canCreateBills] for posting, [canMarkAttendance] for marking)
  /// but never the reversal. Deliberately a capability of its own rather than
  /// folded into [canCreateBills], because "may post" and "may reverse what
  /// was posted" are a real asymmetry here - unlike the
  /// `canCreateBills`/payment-recording question above, the owner's decision
  /// (6 in the billing brief) draws this line explicitly, so the getters
  /// should too.
  bool get canVoidLedgerEntries => switch (this) {
        Role.admin => true,
        Role.user => false,
      };

  /// Change payroll policy - cycle, divisor, overtime multiplier, weekly off,
  /// the holiday calendar. One edit here silently repays every open cycle,
  /// which is why it sits with the admin rather than with marking.
  bool get canManagePayrollPolicy => switch (this) {
        Role.admin => true,
        Role.user => false,
      };

  /// Add a user, change a user's role, remove a user.
  ///
  /// There is no public sign-up past the first account, so this capability is
  /// the only door into the business.
  bool get canManageUsers => switch (this) {
        Role.admin => true,
        Role.user => false,
      };
}
