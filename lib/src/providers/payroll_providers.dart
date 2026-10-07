import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/attendance_cycle.dart';
import '../core/enums.dart';
import '../models/attendance_entry.dart';
import '../models/payroll_result.dart';
import '../models/worker.dart';
import 'attendance_providers.dart';
import 'repository_providers.dart';
import 'settings_providers.dart';
import 'worker_providers.dart';

typedef PayrollRef = ({String workerId, String cycleKey});

/// The cycle the Register and detail screens are showing.
class SelectedCycleNotifier extends Notifier<String> {
  @override
  String build() =>
      ref.watch(cycleResolverProvider).cycleKeyFor(dateOnly(DateTime.now()));

  void set(String cycleKey) => state = cycleKey;
}

final selectedCycleKeyProvider =
    NotifierProvider<SelectedCycleNotifier, String>(SelectedCycleNotifier.new);

/// One worker's computed cycle.
///
/// Depends on [cycleEntriesProvider] so a mark on the Today screen flows
/// straight through to the payable breakdown. Swapping the fake arithmetic for
/// the real calculator is a single override of `payrollSourceProvider`.
final payrollProvider = FutureProvider.family<PayrollResult?, PayrollRef>(
  (ref, arg) async {
    final all = await ref.watch(allWorkersProvider.future);
    final worker = all.firstWhereOrNull((w) => w.id == arg.workerId);
    if (worker == null) return null;
    final cycle = ref.watch(cycleByKeyProvider(arg.cycleKey));
    // Establishes the dependency that makes this recompute after a mark.
    await ref.watch(cycleEntriesProvider(arg.cycleKey).future);
    return ref
        .watch(payrollSourceProvider)
        .compute(worker: worker, cycle: cycle);
  },
);

// ---------------------------------------------------------------------------
// Muster roll
// ---------------------------------------------------------------------------

/// One worker's line of the register: their mark for every day of the cycle,
/// plus the totals the owner actually reads.
@immutable
class MusterRow {
  const MusterRow({
    required this.worker,
    required this.marks,
    required this.counts,
    required this.otHours,
    required this.workedDays,
    required this.notMarkedDays,
  });

  final Worker worker;

  /// Keyed by `yyyy-MM-dd`. A missing key is not marked, never absent.
  final Map<String, AttendanceEntry> marks;
  final Map<AttendanceStatus, int> counts;
  final double otHours;
  final double workedDays;
  final int notMarkedDays;

  AttendanceEntry? markOn(DateTime day) => marks[dateKeyOf(day)];

  int countOf(AttendanceStatus s) => counts[s] ?? 0;
}

@immutable
class MusterData {
  const MusterData({
    required this.cycle,
    required this.rows,
    required this.holidayKeys,
    required this.weeklyOffKeys,
  });

  final AttendanceCycle cycle;
  final List<MusterRow> rows;
  final Set<String> holidayKeys;
  final Set<String> weeklyOffKeys;

  List<DateTime> get days => cycle.days;

  bool get isEmpty => rows.isEmpty;
}

final musterProvider = FutureProvider.family<MusterData, String>(
  (ref, cycleKey) async {
    final cycle = ref.watch(cycleByKeyProvider(cycleKey));
    final settings = ref.watch(settingsProvider);
    // Awaited, not read synchronously: the register must never render as
    // "nobody on the books" just because the worker stream has not arrived.
    final all = await ref.watch(allWorkersProvider.future);
    final workers = all.where((w) => employedDuring(w, cycle)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final entries = await ref.watch(cycleEntriesProvider(cycleKey).future);
    final holidays =
        ref.watch(holidayMapProvider((from: cycle.start, to: cycle.end)));

    final byWorker = <String, Map<String, AttendanceEntry>>{};
    for (final e in entries) {
      (byWorker[e.workerId] ??= <String, AttendanceEntry>{})[e.dateKey] = e;
    }

    final rows = <MusterRow>[];
    for (final w in workers) {
      final marks = byWorker[w.id] ?? const <String, AttendanceEntry>{};
      final counts = <AttendanceStatus, int>{};
      var ot = 0.0;
      var worked = 0.0;
      for (final e in marks.values) {
        counts[e.status] = (counts[e.status] ?? 0) + 1;
        ot += e.otHours;
        worked += e.status.workedDays;
      }
      final eligible =
          cycle.eligibleDays(from: w.joiningDate, to: w.exitDate);
      final gap = eligible - marks.length;
      rows.add(
        MusterRow(
          worker: w,
          marks: marks,
          counts: counts,
          otHours: ot,
          workedDays: worked,
          notMarkedDays: gap > 0 ? gap : 0,
        ),
      );
    }

    return MusterData(
      cycle: cycle,
      rows: rows,
      holidayKeys: holidays.keys.toSet(),
      weeklyOffKeys: {
        for (final d in cycle.days)
          if (settings.isWeeklyOff(d)) dateKeyOf(d),
      },
    );
  },
);
