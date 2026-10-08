/// Firestore implementations of the eight repository interfaces in
/// `lib/src/repositories/repositories.dart`.
///
/// The app should import this one file and go through
/// [FirebaseRepositories.initialize] and [FirebaseRepositories.forBusiness];
/// the individual classes are exported for tests and for anyone who needs the
/// non-interface extras ([FirebaseLedgerRepository.recomputeBalance]).
library;

export 'firebase_attendance_repository.dart';
export 'firebase_holiday_repository.dart';
export 'firebase_ledger_repository.dart';
export 'firebase_payroll_repository.dart';
export 'firebase_repositories.dart';
export 'firebase_session_repository.dart';
export 'firebase_settings_repository.dart';
export 'firebase_user_repository.dart';
export 'firebase_worker_repository.dart';
export 'firestore_codec.dart';
export 'firestore_refs.dart';
