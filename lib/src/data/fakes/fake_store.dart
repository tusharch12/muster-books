import 'dart:async';

import '../../core/attendance_cycle.dart';
import '../../models/attendance_entry.dart';
import '../../models/business_settings.dart';
import '../../models/ledger.dart';
import '../../models/payroll_result.dart';
import '../../models/wage.dart';
import '../../models/worker.dart';
import 'seed_data.dart';

/// A tiny change-notifying collection. Emits the current value on subscribe,
/// then again on every [bump], which is all a fake needs to behave like a
/// Firestore snapshot stream.
class Tick {
  final _controller = StreamController<void>.broadcast();

  Stream<T> watch<T>(T Function() read) async* {
    yield read();
    yield* _controller.stream.map((_) => read());
  }

  void bump() {
    if (!_controller.isClosed) _controller.add(null);
  }

  Future<void> close() => _controller.close();
}

/// The single in-memory source of truth behind every fake repository.
///
/// Repositories are thin views over this, so a write through one of them shows
/// up on every screen watching another - exactly like the real backend.
class FakeStore {
  FakeStore.seeded({DateTime? today}) : this.fromSeed(buildSeed(today: today));

  FakeStore.fromSeed(SeedBundle seed)
      : settings = seed.settings,
        workers = [...seed.workers],
        wages = {
          for (final e in seed.wages.entries) e.key: [...e.value],
        },
        attendance = {...seed.attendance},
        holidays = {...seed.holidays},
        parties = [...seed.parties],
        ledgerEntries = {
          for (final e in seed.ledgerEntries.entries) e.key: [...e.value],
        },
        lockedCycleKeys = {...seed.lockedCycleKeys};

  BusinessSettings settings;
  final List<Worker> workers;
  final Map<String, List<Wage>> wages;

  /// Keyed by `{workerId}_{yyyyMMdd}`. A missing key is "not marked" - the one
  /// invariant the whole app leans on.
  final Map<String, AttendanceEntry> attendance;
  final List<AttendanceLog> logs = [];
  final Map<String, Holiday> holidays;
  final List<LedgerParty> parties;
  final Map<String, List<LedgerEntry>> ledgerEntries;
  final Map<String, PayrollResult> savedPayroll = {};
  final Set<String> lockedCycleKeys;

  final workerTick = Tick();
  final wageTick = Tick();
  final attendanceTick = Tick();
  final settingsTick = Tick();
  final holidayTick = Tick();
  final ledgerTick = Tick();
  final payrollTick = Tick();

  List<AttendanceEntry> entriesForDay(DateTime date) {
    final key = dateKeyOf(date);
    return attendance.values.where((e) => e.dateKey == key).toList();
  }

  List<AttendanceEntry> entriesForCycle(String cycleKey) =>
      attendance.values.where((e) => e.cycleKey == cycleKey).toList();

  bool isCycleLocked(String cycleKey) => lockedCycleKeys.contains(cycleKey);

  double balanceOf(String partyId) =>
      (ledgerEntries[partyId] ?? const <LedgerEntry>[])
          .fold(0.0, (sum, e) => sum + e.signedAmount);

  Future<void> dispose() async {
    await Future.wait([
      workerTick.close(),
      wageTick.close(),
      attendanceTick.close(),
      settingsTick.close(),
      holidayTick.close(),
      ledgerTick.close(),
      payrollTick.close(),
    ]);
  }
}
