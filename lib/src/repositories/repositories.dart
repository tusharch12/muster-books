import '../core/enums.dart';
import '../core/roles.dart';
import '../models/app_user.dart';
import '../models/attendance_entry.dart';
import '../models/bill.dart';
import '../models/business_settings.dart';
import '../models/ledger.dart';
import '../models/payroll_result.dart';
import '../models/wage.dart';
import '../models/worker.dart';

/// Who is signed in, which business they are operating on, and what they may
/// do in it.
///
/// This is the projection of the signed-in [AppUser] that the UI gates on, and
/// it is intentionally the smallest one: identity, business, role. Screens ask
/// `session.role.canViewWages`; nothing needs the rest of the user document.
class Session {
  const Session({
    required this.uid,
    required this.bizId,
    required this.role,
    this.displayName,
    this.email,
  });

  final String uid;

  /// Read from the user document, no longer derived from [uid]. A business has
  /// several users now, so there is nothing to derive it from.
  final String bizId;

  /// What this session may do. Required, and with no default on purpose: a
  /// role is the one field where a convenient fallback is a security bug
  /// waiting to happen. The data layer that built this session read a real
  /// user document, or it should have yielded null instead.
  final Role role;

  /// Sourced from [AppUser.name].
  final String? displayName;

  /// Sourced from [AppUser.email]. Here so a screen can show who is signed in
  /// without fetching the user document, and so [actor] has a human-readable
  /// fallback.
  final String? email;

  /// Stamped onto `markedBy` / `editedBy` / `lockedBy`.
  ///
  /// These strings are audit history: they are written once and read back
  /// years later, so the preference is for whatever a person will still
  /// recognise. Name first, then the email address now that there is one, and
  /// a uid only when nothing else exists.
  String get actor {
    if (displayName?.isNotEmpty == true) return displayName!;
    if (email?.isNotEmpty == true) return email!;
    return uid;
  }

  /// Prefer a named capability (`session.role.canManageUsers`) in screens.
  /// This is for the few places that genuinely mean the role itself, such as
  /// counting admins.
  bool get isAdmin => role == Role.admin;
}

/// Email and password, and nothing else.
///
/// The app used to sign in anonymously: one owner, one device, `bizId == uid`,
/// no password for a site supervisor to forget. Roles end that. Two people
/// with different permissions need two durable identities that survive a
/// reinstall, and an anonymous uid survives nothing.
///
/// There is exactly one route into a business per account:
///
///  * [signUpFirstAdmin] **creates a business.** It is the only sign-up, and
///    the account it creates is that business's first admin. It is public
///    because it has to be - nobody exists yet to authorise it - and it is
///    harmless because it cannot touch an existing business, only start a new
///    one.
///  * Every later account is created by an admin through [UserRepository].
///    There is deliberately no general sign-up: this is a business's private
///    ledger, and a self-service form would mean a stranger choosing their own
///    way in. Access is granted, never requested.
///
/// Password reset flows are not part of this contract yet. An admin can
/// re-create an account; add a reset when the owner asks for one.
abstract class SessionRepository {
  /// Null when nobody is signed in - **and also when a signed-in uid has no
  /// user document in any business**. A removed user whose auth credential
  /// still works is signed out, not a guest with reduced rights. See the
  /// "membership is the permission" note on [AppUser].
  Stream<Session?> watchSession();

  /// Creates a brand-new business and its first admin, in that order.
  ///
  /// Implementations must treat this as one unit: an auth account whose
  /// business or user document failed to write is an account that can sign in
  /// and see nothing, and a business with no user document has no admin and so
  /// is already in the state [checkKeepsAnAdmin] exists to prevent.
  ///
  /// [businessName] is optional - the existing data layer falls back to the
  /// person's name, then to a literal.
  Future<Session> signUpFirstAdmin({
    required String email,
    required String password,
    required String name,
    String? businessName,
  });

  /// Signs an existing account in and resolves its business and role from its
  /// user document. Must fail, rather than inventing a session, when the
  /// credential is valid but no user document exists.
  Future<Session> signIn({
    required String email,
    required String password,
  });

  Future<void> signOut();
}

/// Admin-only user management for one business.
///
/// Enforcement is the data layer's and the security rules' job - an interface
/// cannot stop a caller - but the shape here is chosen to make misuse take
/// effort:
///
///  * **No `bizId` parameter anywhere.** An instance is bound to the
///    signed-in business the way the other repositories are, so there is no
///    argument a caller could pass to address somebody else's users.
///  * **No `updateUser(AppUser)`.** A blanket setter would let "rename a user"
///    carry a role change, a business change or an email rewrite in the same
///    write, and a screen that forgot to re-read first would roll back a
///    promotion made elsewhere. [changeRole] is the only way a role moves.
///  * Every mutating method refuses the last-admin case.
abstract class UserRepository {
  /// Everyone in this business, for the user-management screen.
  Stream<List<AppUser>> watchUsers();

  /// Read-once form, and the list the last-admin guard should be fed from
  /// inside a transaction.
  Future<List<AppUser>> getUsers();

  /// Creates an account and its membership in this business.
  ///
  /// Implementation note for whoever wires this up: a client cannot create an
  /// account for someone else without being signed in as them -
  /// `createUserWithEmailAndPassword` replaces the current session. Doing this
  /// from the admin's device needs a secondary `FirebaseApp` whose auth state
  /// is thrown away afterwards; the alternative is a callable function holding
  /// the Admin SDK. Pick one before building the add-user screen, because the
  /// answer decides whether the admin gets bounced back to the login screen.
  ///
  /// No last-admin concern here: adding a user can only raise the admin count.
  Future<AppUser> addUser({
    required String email,
    required String password,
    required String name,
    required Role role,
  });

  /// Promotes or demotes [uid].
  ///
  /// Must refuse with [LastAdminException] when this would demote the only
  /// admin, checked with [checkKeepsAnAdmin] against the user list read in
  /// the same transaction - a check against a list read a moment earlier can
  /// be raced by a second admin being demoted on another device.
  Future<void> changeRole(String uid, Role role);

  /// Revokes [uid]'s membership of this business.
  ///
  /// This deletes the user document. It does not delete the auth credential,
  /// which a client has no right to do for another person, so the credential
  /// may still authenticate afterwards and must resolve to no session - see
  /// [watchSession] and the note on [AppUser].
  ///
  /// Must refuse with [LastAdminException] when [uid] is the only admin, on
  /// the same terms as [changeRole].
  Future<void> removeUser(String uid);
}

abstract class WorkerRepository {
  Stream<List<Worker>> watchWorkers({bool includeArchived = false});
  Future<List<Worker>> getWorkers({bool includeArchived = false});
  Future<Worker?> getWorker(String id);

  /// Creates the worker together with their opening wage, so a worker can
  /// never exist without a rate.
  Future<String> addWorker(Worker worker, {required Wage openingWage});

  Future<void> updateWorker(Worker worker);

  /// Sets the exit date and archives. Never deletes - payroll history must
  /// survive.
  Future<void> archiveWorker(String id, {required DateTime exitDate});

  /// Duplicate detection before adding someone twice.
  Future<List<Worker>> findByPhone(String phone);

  Stream<List<Wage>> watchWages(String workerId);
  Future<List<Wage>> getWages(String workerId);

  /// Appends a new rate and closes the previous one's [Wage.effectiveTo].
  /// Must never overwrite an existing rate's amount.
  Future<void> addWage(String workerId, Wage wage);

  /// The rate covering [date], or null if the worker had none then.
  Future<Wage?> wageOn(String workerId, DateTime date);
}

abstract class AttendanceRepository {
  Stream<List<AttendanceEntry>> watchDay(DateTime date);
  Future<List<AttendanceEntry>> getDay(DateTime date);
  Future<List<AttendanceEntry>> getCycle(String cycleKey);
  Future<List<AttendanceEntry>> getWorkerCycle(
    String workerId,
    String cycleKey,
  );

  /// Writes one mark. Writes an [AttendanceLog] too when overwriting an
  /// existing mark.
  Future<void> mark(AttendanceEntry entry, {String? reason});

  /// Batched write for "Mark All Present" and its corrections.
  Future<void> markBulk(List<AttendanceEntry> entries, {String? reason});

  /// Removes a mark, returning the day to "not marked".
  Future<void> clearMark(
    String workerId,
    DateTime date, {
    required String by,
    String? reason,
  });

  Stream<List<AttendanceLog>> watchLogs({String? workerId, String? dateKey});
}

abstract class SettingsRepository {
  Stream<BusinessSettings> watchSettings();
  Future<BusinessSettings> getSettings();
  Future<void> saveSettings(BusinessSettings settings);
}

abstract class HolidayRepository {
  Stream<List<Holiday>> watchHolidays({required DateTime from, required DateTime to});
  Future<List<Holiday>> getHolidays({required DateTime from, required DateTime to});
  Future<void> upsertHoliday(Holiday holiday);
  Future<void> deleteHoliday(DateTime date);
}

/// Serves worker advances now and supplier accounts later, discriminated by
/// [LedgerPartyType]. Balances are always recomputed from entries inside a
/// transaction - never written independently.
abstract class LedgerRepository {
  Stream<List<LedgerParty>> watchParties(LedgerPartyType type);
  Future<LedgerParty?> getParty(String id);

  /// Creates the worker's ledger account if it does not exist yet, and
  /// returns its id.
  Future<String> ensureWorkerParty(Worker worker);

  Future<String> addParty(LedgerParty party);

  Stream<List<LedgerEntry>> watchEntries(
    String partyId, {
    DateTime? from,
    DateTime? to,
  });

  Future<List<LedgerEntry>> getEntries(
    String partyId, {
    DateTime? from,
    DateTime? to,
  });

  Future<void> addEntry(LedgerEntry entry);

  /// Removes an entry outright, with no trace.
  ///
  /// **Only for entries that never needed to survive as evidence - a worker
  /// advance, fine or deduction recorded by mistake.** Those remain exactly
  /// as deletable as before; this method's behaviour for them is unchanged.
  ///
  /// It must **never** be reachable for a bill-backed entry - one whose
  /// `refType == 'bill'`. The owner's decision is explicit: bills and
  /// payments on a customer or supplier account may only be voided, never
  /// deleted, once posted (see [voidEntry]). Deleting one would both erase
  /// the audit trail the void mechanism exists to preserve and desync the
  /// linked [Bill], which would still claim to be posted while its ledger
  /// entry quietly vanished.
  ///
  /// This is written as a **documented contract, not a type-level split**,
  /// deliberately: `deleteEntry` and `voidEntry` both operate on the same
  /// `(partyId, entryId)` shape, and a worker-ledger entry and a bill-backed
  /// entry are the same [LedgerEntry] type with no structural difference
  /// between them other than `refType`. Splitting the *type* (a
  /// `WorkerLedgerEntry` distinct from a `BilledLedgerEntry`) would ripple
  /// into `watchEntries`/`getEntries`, the statement provider and every
  /// screen that renders a mixed list of entry types, for a distinction that
  /// is one string comparison. The sharper type-level split is not
  /// recommended here; what **is** required is that the implementation
  /// (Firestore and any fake) checks `refType != 'bill'` before deleting, and
  /// that the security rules enforce the same refusal server-side - the same
  /// two-layer requirement already called out for the balance invariant at
  /// the top of `firestore.rules`.
  Future<void> deleteEntry(String partyId, String entryId);

  /// Reverses a posted entry without deleting it - the only correction
  /// available for a bill-backed entry (`refType == 'bill'`) once it exists,
  /// per the owner's decision that billing entries are voided, never
  /// deleted.
  ///
  /// **Admin-only**, on the same tier as [PayrollRepository.unlock]: both are
  /// the legally-weighted reversal action for their feature, and both require
  /// [reason] for the same audit reason - an unexplained reversal of money
  /// already recorded as owed is exactly the kind of action this app has
  /// chosen, everywhere else, to make expensive to do quietly. Enforcing
  /// "admin-only" is the data layer's and the security rules' job, as with
  /// every other role check in this file; this method's shape is chosen so
  /// that enforcement is a `by`/caller-role check plus a required [reason],
  /// not a convention a caller could skip.
  ///
  /// Must set [LedgerEntry.voidedAt]/`voidedBy`/`voidReason` and must cause
  /// the voided entry to stop contributing to [LedgerParty.balance] - by
  /// re-summing non-voided entries or applying the entry's inverse
  /// `signedAmount`, see the forward-pointing note on [LedgerParty.balance]
  /// for the tradeoff. If [entryId]'s `refType` is `'bill'`, the
  /// implementation must also void the linked [Bill] in the same atomic
  /// unit - see [BillRepository.voidBill] and [Bill]'s class doc comment for
  /// why the two must never be allowed to disagree.
  Future<void> voidEntry(
    String partyId,
    String entryId, {
    required String by,
    required String reason,
  });
}

/// Posts and reads [Bill]s.
///
/// Kept as its own interface rather than folded into [LedgerRepository]
/// because a bill is a different kind of object from a [LedgerEntry] - it has
/// line items, a number, GST reference fields, and a lifecycle
/// (post/void) of its own - even though creating one always posts exactly one
/// [LedgerEntry] as a side effect. Folding bill methods into
/// [LedgerRepository] would make that interface responsible for two
/// documents with different shapes under one roof; keeping them separate
/// mirrors how [WorkerRepository] and [AttendanceRepository] are already two
/// interfaces even though [WorkerRepository.addWorker] atomically creates a
/// [Wage] as a side effect, for exactly the same reason ("a worker can never
/// exist without a rate" - the two documents are created together, but they
/// are not the same kind of thing).
abstract class BillRepository {
  Stream<List<Bill>> watchBills(String partyId);
  Future<List<Bill>> getBills(String partyId);
  Future<Bill?> getBill(String id);

  /// The business's most recent bills across **every** party, customers and
  /// suppliers mixed together, newest first - unlike every other method on
  /// this interface, not scoped to one [Bill.partyId]. Backs the dashboard's
  /// "recent activity" strip, which deliberately shows both directions in
  /// one list rather than a purchases-only view - see
  /// `docs/ledger-ui-improvements.md` for why a combined view was chosen.
  ///
  /// Excludes voided bills, the same rule the receivable/payable totals
  /// already follow - a reversed bill is not "recent activity" a owner
  /// still needs their eye drawn to. [limit] bounds the read; callers should
  /// pass the smallest number the UI actually renders rather than paging
  /// through this - it is a glance list, not the Bills tab.
  Stream<List<Bill>> watchRecentBills({int limit = 5});

  /// Creates [bill] and, in the same atomic unit, posts the [LedgerEntry] it
  /// backs - type `LedgerEntryType.bill`, `refType: 'bill'`,
  /// `refId: bill.id`, `amount: bill.total`, direction resolved by
  /// `LedgerEntryType.bill.directionFor(party)`. Per the owner's decision,
  /// this is called directly by a normal user as well as an admin, and posts
  /// immediately - there is no draft state and no separate review step.
  /// Returns the new bill's id.
  ///
  /// [billNumber] is claimed by the implementation, not passed in - see
  /// [Bill.billNumber]'s doc comment for how provisional that counter still
  /// is.
  Future<String> createBill(Bill bill);

  /// Reverses [id] without deleting it, and voids its linked [LedgerEntry] in
  /// the same atomic unit. **Admin-only**, requires [reason], on the same
  /// terms as [LedgerRepository.voidEntry] - see that method's doc comment;
  /// the two must be implemented as one transaction, never two calls a caller
  /// could leave half-finished.
  Future<void> voidBill(
    String id, {
    required String by,
    required String reason,
  });
}

abstract class PayrollRepository {
  Future<PayrollResult?> getSaved(String workerId, String cycleKey);
  Stream<List<PayrollResult>> watchCycle(String cycleKey);
  Future<bool> isLocked(String workerId, String cycleKey);

  /// Freezes the cycle and records who did it.
  Future<void> lock(PayrollResult result, {required String by});

  /// Admin override. Always audited - a reason is required.
  Future<void> unlock(
    String workerId,
    String cycleKey, {
    required String by,
    required String reason,
  });
}
