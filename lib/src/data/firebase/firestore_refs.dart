import 'package:cloud_firestore/cloud_firestore.dart';

import 'environment.dart';

/// Every Firestore path the app uses, in one place.
///
/// Everything is nested under `/env/{envId}` first - see [environmentId] -
/// then under a single `/businesses/{bizId}` document, with one deliberate
/// exception: see [users] below.
///
/// ```
/// /env/{envId}/users/{uid}                                            AppUser - bizId, email, name, role
/// /env/{envId}/businesses/{bizId}                                     name, ownerUid, createdAt
/// /env/{envId}/businesses/{bizId}/settings/config                     BusinessSettings
/// /env/{envId}/businesses/{bizId}/workers/{workerId}                  Worker
/// /env/{envId}/businesses/{bizId}/workers/{workerId}/wages/{wageId}   Wage        (append-only)
/// /env/{envId}/businesses/{bizId}/attendance/{workerId}_{yyyyMMdd}    AttendanceEntry
/// /env/{envId}/businesses/{bizId}/attendance_log/{autoId}             AttendanceLog (append-only)
/// /env/{envId}/businesses/{bizId}/holidays/{yyyy-MM-dd}               Holiday
/// /env/{envId}/businesses/{bizId}/ledgers/{partyId}                   LedgerParty
/// /env/{envId}/businesses/{bizId}/ledgers/{partyId}/entries/{entryId} LedgerEntry
/// /env/{envId}/businesses/{bizId}/bills/{billId}                      Bill
/// /env/{envId}/businesses/{bizId}/counters/billNumber                 {value: int} - next bill number
/// /env/{envId}/businesses/{bizId}/payrolls/{workerId}_{cycleKey}      PayrollResult
/// /env/{envId}/businesses/{bizId}/payroll_audit/{autoId}              payroll unlock audit
/// ```
///
/// **On `bills` and the `billNumber` counter:** a bill's backing
/// [LedgerEntry] is written at `ledgers/{partyId}/entries/{billId}` -
/// deliberately the *same* id as the bill itself, not an autoId. That is
/// what lets [FirebaseBillRepository.voidBill] and
/// [FirebaseLedgerRepository.voidEntry] (`firebase_bill_repository.dart`,
/// `firebase_ledger_repository.dart`) find the other side of a bill/entry
/// pair by `.doc(id)` alone, with no query - and a transaction's `get()` can
/// only address a document reference, never run a query.
class FirestoreRefs {
  FirestoreRefs(this.bizId, {FirebaseFirestore? firestore, String? envId})
      : db = firestore ?? FirebaseFirestore.instance,
        envId = envId ?? environmentId;

  /// Collection names, so a typo cannot drift between repository and rules.
  static const String envCollection = 'env';
  static const String usersCollection = 'users';
  static const String businessesCollection = 'businesses';
  static const String settingsCollection = 'settings';
  static const String settingsDocId = 'config';
  static const String workersCollection = 'workers';
  static const String wagesCollection = 'wages';
  static const String attendanceCollection = 'attendance';
  static const String attendanceLogCollection = 'attendance_log';
  static const String holidaysCollection = 'holidays';
  static const String ledgersCollection = 'ledgers';
  static const String ledgerEntriesCollection = 'entries';
  static const String billsCollection = 'bills';
  static const String countersCollection = 'counters';
  static const String billNumberCounterDocId = 'billNumber';
  static const String payrollsCollection = 'payrolls';
  static const String payrollAuditCollection = 'payroll_audit';

  final String bizId;
  final FirebaseFirestore db;
  final String envId;

  /// `/env/{envId}` - the root every other path nests under, so a `dev` and
  /// a `prod` build write to disjoint subtrees of the one free-tier database
  /// instead of needing a second (billed) database.
  static DocumentReference<Map<String, dynamic>> envRoot(
    FirebaseFirestore db,
    String envId,
  ) =>
      db.collection(envCollection).doc(envId);

  /// `/env/{envId}/users/{uid}` - deliberately **not** nested under
  /// `/businesses/{bizId}`.
  ///
  /// Every other collection is reached by a document a client already knows
  /// how to address, because `bizId` is already in hand by the time anything
  /// else is read. A user document is the opposite: at sign-in all that
  /// exists is a bare uid, and this collection is how it is turned into a
  /// `bizId` and a role (see `AppUser`'s class comment and
  /// `FirebaseSessionRepository`). Nesting it under a business that is not
  /// yet known would be circular, so it lives at the env root instead and is
  /// addressed with a static method rather than an instance getter - callers
  /// before sign-in have an [FirebaseFirestore], not yet a [FirestoreRefs].
  static CollectionReference<Map<String, dynamic>> users(
    FirebaseFirestore db, {
    String envId = environmentId,
  }) =>
      envRoot(db, envId).collection(usersCollection);

  DocumentReference<Map<String, dynamic>> get business =>
      envRoot(db, envId).collection(businessesCollection).doc(bizId);

  DocumentReference<Map<String, dynamic>> get settings =>
      business.collection(settingsCollection).doc(settingsDocId);

  CollectionReference<Map<String, dynamic>> get workers =>
      business.collection(workersCollection);

  DocumentReference<Map<String, dynamic>> worker(String workerId) =>
      workers.doc(workerId);

  CollectionReference<Map<String, dynamic>> wages(String workerId) =>
      worker(workerId).collection(wagesCollection);

  CollectionReference<Map<String, dynamic>> get attendance =>
      business.collection(attendanceCollection);

  /// Composite id: `{workerId}_{yyyyMMdd}`, from
  /// `AttendanceEntry.docIdFor`. Always addressed by id, never `add()`.
  DocumentReference<Map<String, dynamic>> attendanceDoc(String docId) =>
      attendance.doc(docId);

  CollectionReference<Map<String, dynamic>> get attendanceLog =>
      business.collection(attendanceLogCollection);

  CollectionReference<Map<String, dynamic>> get holidays =>
      business.collection(holidaysCollection);

  DocumentReference<Map<String, dynamic>> holiday(String dateKey) =>
      holidays.doc(dateKey);

  CollectionReference<Map<String, dynamic>> get ledgers =>
      business.collection(ledgersCollection);

  DocumentReference<Map<String, dynamic>> ledgerParty(String partyId) =>
      ledgers.doc(partyId);

  CollectionReference<Map<String, dynamic>> ledgerEntries(String partyId) =>
      ledgerParty(partyId).collection(ledgerEntriesCollection);

  CollectionReference<Map<String, dynamic>> get bills =>
      business.collection(billsCollection);

  DocumentReference<Map<String, dynamic>> bill(String billId) =>
      bills.doc(billId);

  /// The single per-business sequence [FirebaseBillRepository.createBill]
  /// claims a number from, inside a `runTransaction` - see that method's doc
  /// comment for why a transaction, not a batch, is what concurrency-safety
  /// requires here.
  DocumentReference<Map<String, dynamic>> get billNumberCounter =>
      business.collection(countersCollection).doc(billNumberCounterDocId);

  CollectionReference<Map<String, dynamic>> get payrolls =>
      business.collection(payrollsCollection);

  DocumentReference<Map<String, dynamic>> payroll(String payrollId) =>
      payrolls.doc(payrollId);

  CollectionReference<Map<String, dynamic>> get payrollAudit =>
      business.collection(payrollAuditCollection);

  /// A fresh auto id without writing anything, so a batch can reference a
  /// document it is about to create.
  String newId(CollectionReference<Map<String, dynamic>> collection) =>
      collection.doc().id;
}
