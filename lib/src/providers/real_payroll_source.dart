import '../core/attendance_cycle.dart';
import '../core/enums.dart';
import '../models/attendance_entry.dart';
import '../models/payroll_result.dart';
import '../models/worker.dart';
import '../payroll/payroll_calculator.dart';
import '../repositories/repositories.dart';
import 'payroll_source.dart';

/// Feeds the real [PayrollCalculator] from the repositories.
///
/// This is the whole production payroll path. It gathers the four inputs the
/// calculator needs - wage history, marks, holidays, ledger - and does no
/// arithmetic of its own, so there is exactly one implementation of the pay
/// rules and it is the tested one.
///
/// Settings are read through [SettingsRepository] rather than a provider on
/// purpose: `settings_providers.dart` already imports `repository_providers.dart`,
/// so taking settings from a provider here would close an import cycle.
class RealPayrollSource implements PayrollSource {
  const RealPayrollSource({
    required this.workerRepo,
    required this.attendanceRepo,
    required this.holidayRepo,
    required this.ledgerRepo,
    required this.settingsRepo,
  });

  final WorkerRepository workerRepo;
  final AttendanceRepository attendanceRepo;
  final HolidayRepository holidayRepo;
  final LedgerRepository ledgerRepo;
  final SettingsRepository settingsRepo;

  @override
  Future<PayrollResult> compute({
    required Worker worker,
    required AttendanceCycle cycle,
  }) async {
    final settings = await settingsRepo.getSettings();

    final wages = await workerRepo.getWages(worker.id);
    final holidays = await holidayRepo.getHolidays(
      from: cycle.start,
      to: cycle.end,
    );

    final entries = await _entriesFor(worker, cycle, settings.sandwichRule);
    final (advances, deductions) = await _ledgerTotals(worker, cycle);

    return PayrollCalculator(settings: settings).compute(
      worker: worker,
      wages: wages,
      entries: entries,
      cycle: cycle,
      holidays: holidays,
      advances: advances,
      deductions: deductions,
    );
  }

  /// The worker's marks for the cycle.
  ///
  /// When the sandwich rule is on, the calculator needs to see the day either
  /// side of an off-day block to decide whether absence brackets it, and those
  /// neighbours can fall outside the cycle. Those two extra reads only happen
  /// when the rule is actually enabled; with it off - the default - this is a
  /// single query.
  Future<List<AttendanceEntry>> _entriesFor(
    Worker worker,
    AttendanceCycle cycle,
    bool sandwichRule,
  ) async {
    final entries = await attendanceRepo.getWorkerCycle(worker.id, cycle.key);
    if (!sandwichRule) return entries;

    final before = cycle.start.subtract(const Duration(days: 1));
    final after = cycle.end.add(const Duration(days: 1));
    final neighbours = await Future.wait([
      attendanceRepo.getDay(before),
      attendanceRepo.getDay(after),
    ]);

    return [
      ...entries,
      for (final day in neighbours)
        ...day.where((e) => e.workerId == worker.id),
    ];
  }

  /// Advances taken and deductions applied inside this cycle.
  ///
  /// Read-only: it finds the worker's existing ledger account rather than
  /// calling `ensureWorkerParty`, because viewing a payslip should not create
  /// an account as a side effect. A worker with no account yet simply has
  /// nothing to settle.
  Future<(double, double)> _ledgerTotals(
    Worker worker,
    AttendanceCycle cycle,
  ) async {
    final parties = await ledgerRepo.watchParties(LedgerPartyType.worker).first;
    final party = parties
        .where((p) => p.linkedWorkerId == worker.id)
        .firstOrNull;
    if (party == null) return (0.0, 0.0);

    final entries = await ledgerRepo.getEntries(
      party.id,
      from: cycle.start,
      to: cycle.end,
    );

    var advances = 0.0;
    var deductions = 0.0;
    for (final e in entries) {
      switch (e.type) {
        case LedgerEntryType.advance:
          advances += e.amount;
        case LedgerEntryType.fine:
        case LedgerEntryType.deduction:
          deductions += e.amount;
        case LedgerEntryType.payment:
        case LedgerEntryType.bill:
        case LedgerEntryType.credit:
          // Settlement and supplier-side entries do not reduce what this
          // cycle owes; they are what the payout itself records.
          break;
      }
    }
    return (advances, deductions);
  }
}
