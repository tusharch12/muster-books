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

  /// Record a ledger entry - an advance, a fine, a deduction or a payment.
  /// Writing to the ledger is handing out or taking in cash.
  bool get canRecordLedgerEntries => switch (this) {
        Role.admin => true,
        Role.user => false,
      };

  /// Raise a bill.
  ///
  /// **Reserved.** Billing is not built, so nothing reads this yet; it is
  /// here so the billing screens can gate on a capability that already
  /// exists instead of the matrix being reopened when they land. It is
  /// `false` for [Role.user] today: the owner's design gives normal users
  /// bill creation, but granting a permission before anything enforces it
  /// would be a permission nobody has reviewed against real screens. Flipping
  /// this one line is the entire change when billing ships.
  bool get canCreateBills => switch (this) {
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
