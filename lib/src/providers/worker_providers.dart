import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/attendance_cycle.dart';
import '../core/enums.dart';
import '../models/wage.dart';
import '../models/worker.dart';
import 'repository_providers.dart';
import 'settings_providers.dart';

/// One subscription for the whole app, archived included. Every other worker
/// list is a cheap derivation of this, so opening five screens does not open
/// five queries.
final allWorkersProvider = StreamProvider<List<Worker>>(
  (ref) => ref
      .watch(workerRepositoryProvider)
      .watchWorkers(includeArchived: true),
);

final activeWorkersProvider = Provider<List<Worker>>((ref) {
  final all = ref.watch(allWorkersProvider).valueOrNull ?? const [];
  return all.where((w) => w.isActive).toList();
});

/// Active workers who may legally be marked on [date]: excludes anyone who had
/// not joined yet and anyone who had already left.
final markableWorkersProvider = Provider.family<List<Worker>, DateTime>(
  (ref, date) {
    final all = ref.watch(allWorkersProvider).valueOrNull ?? const [];
    final d = dateOnly(date);
    return all
        .where((w) => !w.archived && w.isEmployedOn(d))
        .toList();
  },
);

/// Workers who were on the books at some point during a cycle - the muster
/// roll needs leavers to still appear for the days they worked.
///
/// Keyed by cycle *key*, not by [AttendanceCycle]: the cycle object has no
/// value equality, so using it as a family key would mint a new provider on
/// every rebuild.
final workersInCycleProvider = Provider.family<List<Worker>, String>(
  (ref, cycleKey) {
    final cycle = ref.watch(cycleByKeyProvider(cycleKey));
    final all = ref.watch(allWorkersProvider).valueOrNull ?? const [];
    return all.where((w) => employedDuring(w, cycle)).toList();
  },
);

/// Was this worker on the books at any point inside [cycle]?
bool employedDuring(Worker worker, AttendanceCycle cycle) =>
    !dateOnly(worker.joiningDate).isAfter(cycle.end) &&
    (worker.exitDate == null ||
        !dateOnly(worker.exitDate!).isBefore(cycle.start));

final workerProvider = Provider.family<Worker?, String>((ref, id) {
  final all = ref.watch(allWorkersProvider).valueOrNull ?? const [];
  return all.firstWhereOrNull((w) => w.id == id);
});

final wagesProvider = StreamProvider.family<List<Wage>, String>(
  (ref, workerId) => ref.watch(workerRepositoryProvider).watchWages(workerId),
);

/// The rate in force today, for list subtitles and form defaults.
final currentWageProvider = Provider.family<Wage?, String>((ref, workerId) {
  final wages = ref.watch(wagesProvider(workerId)).valueOrNull ?? const [];
  final today = dateOnly(DateTime.now());
  return wages.firstWhereOrNull((w) => w.coversDate(today)) ??
      wages.firstWhereOrNull((w) => w.effectiveTo == null) ??
      wages.firstOrNull;
});

/// Free-text + filter state for the Workers screen.
@immutable
class WorkerFilter {
  const WorkerFilter({
    this.query = '',
    this.showArchived = false,
    this.wageType,
  });

  final String query;
  final bool showArchived;
  final WageType? wageType;

  WorkerFilter copyWith({
    String? query,
    bool? showArchived,
    WageType? wageType,
    bool clearWageType = false,
  }) =>
      WorkerFilter(
        query: query ?? this.query,
        showArchived: showArchived ?? this.showArchived,
        wageType: clearWageType ? null : (wageType ?? this.wageType),
      );

  @override
  bool operator ==(Object other) =>
      other is WorkerFilter &&
      other.query == query &&
      other.showArchived == showArchived &&
      other.wageType == wageType;

  @override
  int get hashCode => Object.hash(query, showArchived, wageType);
}

class WorkerFilterNotifier extends Notifier<WorkerFilter> {
  @override
  WorkerFilter build() => const WorkerFilter();

  void setQuery(String value) => state = state.copyWith(query: value);

  void setShowArchived(bool value) =>
      state = state.copyWith(showArchived: value);

  void setWageType(WageType? value) => state = value == null
      ? state.copyWith(clearWageType: true)
      : state.copyWith(wageType: value);
}

final workerFilterProvider =
    NotifierProvider<WorkerFilterNotifier, WorkerFilter>(
  WorkerFilterNotifier.new,
);

final filteredWorkersProvider = Provider<List<Worker>>((ref) {
  final all = ref.watch(allWorkersProvider).valueOrNull ?? const [];
  final filter = ref.watch(workerFilterProvider);
  final q = filter.query.trim().toLowerCase();

  return all.where((w) {
    if (filter.showArchived != w.archived) return false;
    if (filter.wageType != null && w.wageType != filter.wageType) return false;
    if (q.isEmpty) return true;
    return w.name.toLowerCase().contains(q) ||
        (w.code ?? '').toLowerCase().contains(q) ||
        (w.phone ?? '').contains(q);
  }).toList();
});

/// Write side for workers and wages.
final workerControllerProvider = Provider<WorkerController>(
  (ref) => WorkerController(ref),
);

class WorkerController {
  const WorkerController(this._ref);

  final Ref _ref;

  Future<List<Worker>> duplicatesByPhone(String phone) =>
      _ref.read(workerRepositoryProvider).findByPhone(phone);

  Future<String> add({
    required String name,
    required WageType wageType,
    required DateTime joiningDate,
    required double openingAmount,
    String? phone,
    String? code,
    double? otHourlyRate,
  }) async {
    final repo = _ref.read(workerRepositoryProvider);
    final id = await repo.addWorker(
      Worker(
        id: '',
        name: name.trim(),
        wageType: wageType,
        joiningDate: dateOnly(joiningDate),
        phone: phone?.trim().isEmpty == true ? null : phone?.trim(),
        code: code?.trim().isEmpty == true ? null : code?.trim(),
      ),
      openingWage: Wage(
        id: '',
        wageType: wageType,
        amount: openingAmount,
        otHourlyRate: wageType == WageType.daily ? otHourlyRate : null,
        effectiveFrom: dateOnly(joiningDate),
      ),
    );
    final worker = await repo.getWorker(id);
    if (worker != null) {
      // Give every worker a ledger account up front, so advances can be
      // recorded the moment they ask.
      await _ref.read(ledgerRepositoryProvider).ensureWorkerParty(worker);
    }
    return id;
  }

  Future<void> update(Worker worker) =>
      _ref.read(workerRepositoryProvider).updateWorker(worker);

  Future<void> archive(String id, DateTime exitDate) => _ref
      .read(workerRepositoryProvider)
      .archiveWorker(id, exitDate: exitDate);

  Future<void> reinstate(Worker worker) =>
      _ref.read(workerRepositoryProvider).updateWorker(
            worker.copyWith(
              archived: false,
              clearExitDate: true,
              updatedAt: DateTime.now(),
            ),
          );

  /// Appends a new rate. The old one is closed, never overwritten.
  Future<void> addWage({
    required String workerId,
    required WageType wageType,
    required double amount,
    required DateTime effectiveFrom,
    double? otHourlyRate,
  }) =>
      _ref.read(workerRepositoryProvider).addWage(
            workerId,
            Wage(
              id: '',
              wageType: wageType,
              amount: amount,
              otHourlyRate: otHourlyRate,
              effectiveFrom: dateOnly(effectiveFrom),
            ),
          );
}
