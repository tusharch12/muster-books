import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/roles.dart';
import '../data/fakes/fake_auth_directory.dart';
import '../data/fakes/fake_repositories.dart';
import '../data/fakes/fake_store.dart';
import '../data/fakes/seed_data.dart';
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

/// The in-memory auth+membership directory behind both [sessionRepositoryProvider]
/// and [userRepositoryProvider]. One instance for the app's lifetime, seeded
/// with the demo admin and normal user from `seed_data.dart`, so there is
/// something real to sign in as with no setup.
///
/// Starts with nobody signed in - unlike the rest of the fakes, auth is
/// meant to be exercised through the login screen, not pre-granted.
final fakeAuthDirectoryProvider = Provider<FakeAuthDirectory>((ref) {
  final directory = FakeAuthDirectory();
  directory.seed(buildSeedAccounts());
  return directory;
});

final sessionRepositoryProvider = Provider<SessionRepository>(
  (ref) => FakeSessionRepository(ref.watch(fakeAuthDirectoryProvider)),
);

/// Scoped to the signed-in business, the same way the Firestore
/// implementation binds to one `bizId`. Falls back to the demo business id
/// before anyone has signed in - there is nothing to manage yet in that case,
/// so the fallback is never actually read from.
final userRepositoryProvider = Provider<UserRepository>(
  (ref) => FakeUserRepository(
    ref.watch(fakeAuthDirectoryProvider),
    bizId: ref.watch(sessionProvider).valueOrNull?.bizId ?? demoBizId,
  ),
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

final billRepositoryProvider = Provider<BillRepository>(
  (ref) => FakeBillRepository(ref.watch(fakeStoreProvider)),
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

/// What the signed-in person may do, watched cheaply by every gated widget.
///
/// Every screen asks `ref.watch(roleProvider).canSomething` rather than
/// re-deriving the role from [sessionProvider] itself, for the same reason
/// `Role`'s capability getters exist: the question a widget wants answered is
/// "may I do this", not "what is my role" or "am I signed in".
///
/// Falls back to [Role.admin] when there is no session, mirroring
/// [actorProvider]'s fallback immediately above: a screen pumped directly in
/// a test, with no login flow in front of it, should behave exactly as it did
/// before roles existed. In the running app this fallback is never actually
/// reached as "logged in with full power" - [AuthGate] shows the login screen
/// for a null session before any gated screen is ever built, so a null
/// session and an admin session are only interchangeable from in here down,
/// never from the root of the widget tree.
final roleProvider = Provider<Role>((ref) {
  final session = ref.watch(sessionProvider).valueOrNull;
  return session?.role ?? Role.admin;
});
