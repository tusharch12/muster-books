import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/fakes/fake_repositories.dart';
import '../data/fakes/fake_store.dart';
import '../repositories/repositories.dart';
import 'payroll_source.dart';
import 'real_payroll_source.dart';

/// Every dependency the UI has on the outside world, in one file.
///
/// All of these are plain `Provider`s over abstract interfaces, so the whole
/// app can be pointed at Firestore by overriding them in `ProviderScope`:
///
/// ```dart
/// ProviderScope(
///   overrides: [
///     workerRepositoryProvider.overrideWithValue(FirestoreWorkerRepository(db, bizId)),
///     // ...
///   ],
/// )
/// ```
///
/// No widget imports a repository implementation.

/// The in-memory backend. Overridden away entirely once Firestore lands.
final fakeStoreProvider = Provider<FakeStore>((ref) {
  final store = FakeStore.seeded();
  ref.onDispose(store.dispose);
  return store;
});

final sessionRepositoryProvider = Provider<SessionRepository>(
  (ref) => FakeSessionRepository(),
);

final workerRepositoryProvider = Provider<WorkerRepository>(
  (ref) => FakeWorkerRepository(ref.watch(fakeStoreProvider)),
);

final attendanceRepositoryProvider = Provider<AttendanceRepository>(
  (ref) => FakeAttendanceRepository(ref.watch(fakeStoreProvider)),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => FakeSettingsRepository(ref.watch(fakeStoreProvider)),
);

final holidayRepositoryProvider = Provider<HolidayRepository>(
  (ref) => FakeHolidayRepository(ref.watch(fakeStoreProvider)),
);

final ledgerRepositoryProvider = Provider<LedgerRepository>(
  (ref) => FakeLedgerRepository(ref.watch(fakeStoreProvider)),
);

final payrollRepositoryProvider = Provider<PayrollRepository>(
  (ref) => FakePayrollRepository(ref.watch(fakeStoreProvider)),
);

/// The real payroll engine, fed from whichever repositories are in scope.
///
/// It is deliberately built from the repository providers rather than the
/// fake store, so pointing the app at Firestore moves payroll across with it
/// and no override of this provider is needed.
final payrollSourceProvider = Provider<PayrollSource>(
  (ref) => RealPayrollSource(
    workerRepo: ref.watch(workerRepositoryProvider),
    attendanceRepo: ref.watch(attendanceRepositoryProvider),
    holidayRepo: ref.watch(holidayRepositoryProvider),
    ledgerRepo: ref.watch(ledgerRepositoryProvider),
    settingsRepo: ref.watch(settingsRepositoryProvider),
  ),
);

final sessionProvider = StreamProvider<Session?>(
  (ref) => ref.watch(sessionRepositoryProvider).watchSession(),
);

/// Stamped onto `markedBy` / `editedBy`. Falls back to a readable literal so
/// attendance can still be marked before auth is wired up.
final actorProvider = Provider<String>((ref) {
  final session = ref.watch(sessionProvider).valueOrNull;
  return session?.actor ?? 'Owner';
});
