import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../firebase_options.dart';
import '../../repositories/repositories.dart';
import 'environment.dart';
import 'firebase_attendance_repository.dart';
import 'firebase_bill_repository.dart';
import 'firebase_holiday_repository.dart';
import 'firebase_ledger_repository.dart';
import 'firebase_payroll_repository.dart';
import 'firebase_session_repository.dart';
import 'firebase_settings_repository.dart';
import 'firebase_user_repository.dart';
import 'firebase_worker_repository.dart';
import 'firestore_refs.dart';

/// One place that builds all eight Firestore repositories for a business.
///
/// Typical wiring:
///
/// ```dart
/// await FirebaseRepositories.initialize();          // once, before runApp
/// final session =
///     await firebaseSession().signIn(email: email, password: password);
/// final repos = FirebaseRepositories.forBusiness(session.bizId);
/// ```
///
/// [session] is deliberately separate from [forBusiness]: `bizId` is not known
/// until someone has signed in, so the session repository has to be reachable
/// before the rest of the graph can be constructed.
class FirebaseRepositories {
  FirebaseRepositories._({
    required this.bizId,
    required this.refs,
    required this.session,
    required this.users,
    required this.workers,
    required this.attendance,
    required this.settings,
    required this.holidays,
    required this.ledger,
    required this.bills,
    required this.payroll,
  });

  /// Builds every repository for [bizId].
  ///
  /// [firestore] and [auth] are injectable for tests against the Firestore
  /// emulator; production passes neither and gets the default instances.
  factory FirebaseRepositories.forBusiness(
    String bizId, {
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    String envId = environmentId,
  }) {
    final refs = FirestoreRefs(bizId, firestore: firestore, envId: envId);
    return FirebaseRepositories._(
      bizId: bizId,
      refs: refs,
      session: FirebaseSessionRepository(auth: auth, firestore: refs.db),
      users: FirebaseUserRepository(refs),
      workers: FirebaseWorkerRepository(refs),
      attendance: FirebaseAttendanceRepository(refs),
      settings: FirebaseSettingsRepository(refs),
      holidays: FirebaseHolidayRepository(refs),
      ledger: FirebaseLedgerRepository(refs),
      bills: FirebaseBillRepository(refs),
      payroll: FirebasePayrollRepository(refs),
    );
  }

  final String bizId;
  final FirestoreRefs refs;

  final SessionRepository session;
  final UserRepository users;
  final WorkerRepository workers;
  final AttendanceRepository attendance;
  final SettingsRepository settings;
  final HolidayRepository holidays;
  final LedgerRepository ledger;
  final BillRepository bills;
  final PayrollRepository payroll;

  static bool _initialized = false;

  /// Initialises Firebase and turns on **offline persistence**, before any
  /// Firestore object is touched.
  ///
  /// This is the single most important call in the data layer. Attendance is
  /// marked at a site with no signal: with persistence on, reads are served
  /// from the on-device cache and writes are queued durably and replayed when
  /// the network returns, so "Mark All Present" works the same with or without
  /// a connection. `FirebaseFirestore.settings` may only be assigned before
  /// the instance is first used, which is why this must run before `runApp`
  /// and before any repository is constructed.
  ///
  /// `Settings.persistenceEnabled` covers every platform in
  /// cloud_firestore 5.x, web included - the old web-only
  /// `enablePersistence()` call is deprecated and no longer needed. On web the
  /// browser may still refuse the IndexedDB lock (a second tab, or private
  /// browsing); Firestore falls back to a memory cache on its own rather than
  /// failing startup.
  static Future<void> initialize({FirebaseOptions? options}) async {
    if (_initialized) return;

    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: options ?? DefaultFirebaseOptions.currentPlatform,
      );
    }

    final db = FirebaseFirestore.instance;
    db.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );

    _initialized = true;
  }

  /// Turns off the local write queue, for a "work offline" toggle or a test.
  static Future<void> goOffline() =>
      FirebaseFirestore.instance.disableNetwork();

  /// Resumes syncing and flushes anything queued while offline.
  static Future<void> goOnline() => FirebaseFirestore.instance.enableNetwork();
}

/// The session repository, reachable before a `bizId` exists.
///
/// Sign-in has to happen before [FirebaseRepositories.forBusiness] can be
/// called, because `bizId` is derived from the signed-in uid.
SessionRepository firebaseSession({
  FirebaseAuth? auth,
  FirebaseFirestore? firestore,
  String envId = environmentId,
}) =>
    FirebaseSessionRepository(auth: auth, firestore: firestore, envId: envId);
