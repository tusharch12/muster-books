import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/attendance_cycle.dart';
import '../core/enums.dart';
import '../models/attendance_entry.dart';
import '../models/worker.dart';
import 'repository_providers.dart';
import 'settings_providers.dart';
import 'worker_providers.dart';

/// Identifies one cell of the attendance grid.
typedef DayWorkerRef = ({String workerId, DateTime date});

/// The date the Today screen is showing. Always midnight-normalised, which is
/// what makes it safe as a provider family key.
class SelectedDateNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => dateOnly(DateTime.now());

  void set(DateTime date) => state = dateOnly(date);

  void shift(int days) => state = dateOnly(state.add(Duration(days: days)));

  void today() => state = dateOnly(DateTime.now());
}

final selectedDateProvider =
    NotifierProvider<SelectedDateNotifier, DateTime>(SelectedDateNotifier.new);

/// One day's marks, indexed by worker id.
///
/// A worker missing from this map is NOT MARKED. Nothing downstream may
/// substitute [AttendanceStatus.absent] for a missing key.
final dayEntriesProvider =
    StreamProvider.family<Map<String, AttendanceEntry>, DateTime>(
  (ref, date) => ref
      .watch(attendanceRepositoryProvider)
      .watchDay(dateOnly(date))
      .map((list) => {for (final e in list) e.workerId: e}),
);

/// One worker's mark for one day, or null for not marked.
///
/// Rows watch this instead of the whole day map. Because the repository keeps
/// untouched entries as the same instance, marking one worker leaves every
/// other row's value identical, and Riverpod skips rebuilding them. That is
/// what keeps a 100-worker list at 60 fps on a single tap.
final entryForProvider = Provider.family<AttendanceEntry?, DayWorkerRef>(
  (ref, ref2) {
    final map = ref.watch(dayEntriesProvider(ref2.date)).valueOrNull;
    return map?[ref2.workerId];
  },
);

/// "18 / 25 marked" - the figure that stops someone being silently missed.
@immutable
class MarkProgress {
  const MarkProgress({required this.marked, required this.total});

  final int marked;
  final int total;

  int get pending => total - marked;
  bool get isComplete => total > 0 && marked >= total;
  double get fraction => total == 0 ? 0 : marked / total;

  @override
  bool operator ==(Object other) =>
      other is MarkProgress && other.marked == marked && other.total == total;

  @override
  int get hashCode => Object.hash(marked, total);
}

final markProgressProvider = Provider.family<MarkProgress, DateTime>(
  (ref, date) {
    final workers = ref.watch(markableWorkersProvider(date));
    final marks = ref.watch(dayEntriesProvider(date)).valueOrNull ?? const {};
    final marked = workers.where((w) => marks.containsKey(w.id)).length;
    return MarkProgress(marked: marked, total: workers.length);
  },
);

/// Why a day cannot be edited, if it cannot.
enum DayBlock {
  /// Editable, and it is today.
  none,

  /// Editable, but it is in the past - the owner gets a warning.
  backdated,

  /// Beyond `settings.allowBackdateDays`.
  tooOld,

  /// The payroll cycle has been paid and frozen.
  cycleLocked,

  /// Tomorrow has not happened yet.
  future,
}

@immutable
class DayStatus {
  const DayStatus({
    required this.date,
    required this.block,
    required this.daysBack,
    required this.allowedBackdateDays,
    required this.cycle,
  });

  final DateTime date;
  final DayBlock block;
  final int daysBack;
  final int allowedBackdateDays;
  final AttendanceCycle cycle;

  bool get canEdit => block == DayBlock.none || block == DayBlock.backdated;
  bool get isReadOnly => !canEdit;

  /// A sentence the owner can act on, or null when everything is normal.
  String? get message => switch (block) {
        DayBlock.none => null,
        DayBlock.backdated =>
          'You are editing a past date - $daysBack ${daysBack == 1 ? 'day' : 'days'} ago. '
              'Changes are recorded in the edit history.',
        DayBlock.tooOld =>
          'This date is $daysBack days old. Attendance can only be changed up '
              'to $allowedBackdateDays days back. Raise the backdate window in '
              'Settings if you need to fix it.',
        DayBlock.cycleLocked =>
          'The ${cycle.key} payroll cycle has been paid and locked, so this '
              'day is read-only. An admin must unlock the cycle to change it.',
        DayBlock.future =>
          'This day has not happened yet. You can only mark attendance up to '
              'today.',
      };
}

/// True when anything in the cycle has been frozen by a payout.
final cycleLockedProvider = StreamProvider.family<bool, String>(
  (ref, cycleKey) => ref
      .watch(payrollRepositoryProvider)
      .watchCycle(cycleKey)
      .map((results) => results.any((r) => r.isLocked)),
);

final dayStatusProvider = Provider.family<DayStatus, DateTime>((ref, date) {
  final settings = ref.watch(settingsProvider);
  final cycle = ref.watch(cycleForDateProvider(date));
  final locked = ref.watch(cycleLockedProvider(cycle.key)).valueOrNull ?? false;
  final today = dateOnly(DateTime.now());
  final d = dateOnly(date);
  final daysBack = today.difference(d).inDays;

  final block = switch (0) {
    _ when daysBack < 0 => DayBlock.future,
    _ when locked => DayBlock.cycleLocked,
    _ when daysBack > settings.allowBackdateDays => DayBlock.tooOld,
    _ when daysBack > 0 => DayBlock.backdated,
    _ => DayBlock.none,
  };

  return DayStatus(
    date: d,
    block: block,
    daysBack: daysBack,
    allowedBackdateDays: settings.allowBackdateDays,
    cycle: cycle,
  );
});

/// The status "Mark all" should apply on a given day.
///
/// On a weekly off or a declared holiday, filling everyone in as Present would
/// be wrong and would quietly cost the owner money, so the bulk action adapts
/// to the day.
final bulkStatusProvider = Provider.family<AttendanceStatus, DateTime>(
  (ref, date) {
    if (ref.watch(holidayOnProvider(date)) != null) {
      return AttendanceStatus.holiday;
    }
    if (ref.watch(settingsProvider).isWeeklyOff(date)) {
      return AttendanceStatus.weeklyOff;
    }
    return AttendanceStatus.present;
  },
);

/// Result of a bulk fill, so the screen can report it and offer an undo.
@immutable
class BulkFillOutcome {
  const BulkFillOutcome({
    required this.filled,
    required this.skipped,
    required this.status,
    required this.date,
  });

  final List<String> filled;
  final int skipped;
  final AttendanceStatus status;
  final DateTime date;

  bool get didNothing => filled.isEmpty;
}

final attendanceControllerProvider = Provider<AttendanceController>(
  (ref) => AttendanceController(ref),
);

class AttendanceController {
  const AttendanceController(this._ref);

  final Ref _ref;

  /// The register and the payable breakdown are cycle-scoped futures; a write
  /// to any day inside a cycle makes them stale.
  void _refreshCycle(DateTime date) {
    _ref.invalidate(
      cycleEntriesProvider(_ref.read(cycleResolverProvider).cycleKeyFor(date)),
    );
  }

  AttendanceEntry _build({
    required String workerId,
    required DateTime date,
    required AttendanceStatus status,
    double otHours = 0,
    String? note,
  }) {
    final d = dateOnly(date);
    return AttendanceEntry(
      workerId: workerId,
      date: d,
      cycleKey: _ref.read(cycleResolverProvider).cycleKeyFor(d),
      status: status,
      otHours: otHours,
      note: note,
      markedBy: _ref.read(actorProvider),
      markedAt: DateTime.now(),
    );
  }

  Future<void> setStatus({
    required String workerId,
    required DateTime date,
    required AttendanceStatus status,
    double? otHours,
    String? note,
    String? reason,
  }) async {
    final existing =
        _ref.read(entryForProvider((workerId: workerId, date: dateOnly(date))));
    await _ref.read(attendanceRepositoryProvider).mark(
          _build(
            workerId: workerId,
            date: date,
            status: status,
            otHours: otHours ?? existing?.otHours ?? 0,
            note: note ?? existing?.note,
          ),
          reason: reason,
        );
    _refreshCycle(date);
  }

  /// Overtime can be recorded on any status, including a holiday. If the day
  /// is not marked yet we do not invent Present - we keep the mark absent and
  /// let the owner choose, except when they explicitly pass [fallbackStatus].
  Future<void> setOvertime({
    required String workerId,
    required DateTime date,
    required double otHours,
    AttendanceStatus? fallbackStatus,
  }) async {
    final existing =
        _ref.read(entryForProvider((workerId: workerId, date: dateOnly(date))));
    final status = existing?.status ?? fallbackStatus;
    if (status == null) return;
    await _ref.read(attendanceRepositoryProvider).mark(
          _build(
            workerId: workerId,
            date: date,
            status: status,
            otHours: otHours,
            note: existing?.note,
          ),
          reason: 'Overtime updated',
        );
  }

  Future<void> clear({
    required String workerId,
    required DateTime date,
    String? reason,
  }) async {
    await _ref.read(attendanceRepositoryProvider).clearMark(
          workerId,
          dateOnly(date),
          by: _ref.read(actorProvider),
          reason: reason,
        );
    _refreshCycle(date);
  }

  /// Fills every *unmarked* worker. Existing marks are never overwritten -
  /// the real flow is "mark all, then fix the exceptions", and clobbering a
  /// correction the owner just made would be the worst possible behaviour.
  Future<BulkFillOutcome> fillUnmarked(DateTime date) async {
    final d = dateOnly(date);
    final status = _ref.read(bulkStatusProvider(d));
    final workers = _ref.read(markableWorkersProvider(d));
    // Never guess here: filling a worker who is already marked would wipe a
    // correction. If the day has not loaded yet, wait for it.
    final Map<String, AttendanceEntry> marks =
        _ref.read(dayEntriesProvider(d)).valueOrNull ??
            await _ref.read(dayEntriesProvider(d).future);

    final pending =
        workers.where((w) => !marks.containsKey(w.id)).toList(growable: false);

    if (pending.isNotEmpty) {
      await _ref.read(attendanceRepositoryProvider).markBulk(
            [
              for (final w in pending)
                _build(workerId: w.id, date: d, status: status),
            ],
            reason: 'Bulk fill',
          );
      _refreshCycle(d);
    }

    return BulkFillOutcome(
      filled: [for (final w in pending) w.id],
      skipped: workers.length - pending.length,
      status: status,
      date: d,
    );
  }

  /// Undo for [fillUnmarked]: returns those workers to "not marked", which is
  /// a different thing from marking them absent.
  Future<void> undoFill(BulkFillOutcome outcome) async {
    for (final id in outcome.filled) {
      await clear(
        workerId: id,
        date: outcome.date,
        reason: 'Bulk fill undone',
      );
    }
  }
}

/// Every mark in a cycle.
///
/// [AttendanceRepository] exposes a stream for a single day but only a future
/// for a whole cycle, so this is a future that the controller invalidates
/// after every write. When the repository grows a `watchCycle`, this becomes a
/// StreamProvider and the invalidation calls below can be deleted.
final cycleEntriesProvider =
    FutureProvider.family<List<AttendanceEntry>, String>(
  (ref, cycleKey) =>
      ref.watch(attendanceRepositoryProvider).getCycle(cycleKey),
);

/// Statuses offered for a worker, straight from the domain. Daily-wage workers
/// get Double shift; monthly workers get overtime hours instead.
List<AttendanceStatus> statusesFor(Worker worker) =>
    AttendanceStatus.selectableFor(worker.wageType);
