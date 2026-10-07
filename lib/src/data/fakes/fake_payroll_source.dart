import 'package:collection/collection.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../models/ledger.dart';
import '../../models/payroll_result.dart';
import '../../models/worker.dart';
import '../../providers/payroll_source.dart';
import 'fake_store.dart';

/// Stand-in for the real payroll calculator.
///
/// It is deliberately simple and lives under `data/fakes/` so nobody mistakes
/// it for the production engine. It reads the same inputs the real one will
/// (marks, wage history, settings, ledger) and produces plausible numbers, so
/// every payable-breakdown surface can be designed and tested now.
///
/// Replace by overriding `payrollSourceProvider`. Nothing else changes.
class FakePayrollSource implements PayrollSource {
  const FakePayrollSource(this._store);

  final FakeStore _store;

  @override
  Future<PayrollResult> compute({
    required Worker worker,
    required AttendanceCycle cycle,
  }) async {
    final settings = _store.settings;
    final entries = _store
        .entriesForCycle(cycle.key)
        .where((e) => e.workerId == worker.id)
        .toList();

    final counts = <AttendanceStatus, int>{};
    var otHours = 0.0;
    var lopUnits = 0.0;
    var payableUnits = 0.0;
    for (final e in entries) {
      counts[e.status] = (counts[e.status] ?? 0) + 1;
      otHours += e.otHours;
      lopUnits += e.status.lopUnitsMonthly;
      payableUnits += e.status.payableUnitsDaily;
    }

    final eligibleDays = cycle.eligibleDays(
      from: worker.joiningDate,
      to: worker.exitDate,
    );

    final wage = (_store.wages[worker.id] ?? const [])
        .sortedBy<DateTime>((w) => w.effectiveFrom)
        .reversed
        .firstWhereOrNull((w) => w.coversDate(cycle.end)) ??
        (_store.wages[worker.id] ?? const []).lastOrNull;
    final amount = wage?.amount ?? 0;

    final divisor = switch (settings.salaryDivisor) {
      SalaryDivisor.calendar => cycle.dayCount.toDouble(),
      SalaryDivisor.fixed30 => 30.0,
      SalaryDivisor.fixed26 => 26.0,
      SalaryDivisor.workingDays => _workingDays(cycle).toDouble(),
    };

    final double perDay;
    final double basePay;
    final double lopDays;

    if (worker.wageType == WageType.monthly) {
      perDay = divisor == 0 ? 0 : amount / divisor;
      lopDays = lopUnits;
      final prorated = amount * (eligibleDays / cycle.dayCount);
      basePay = (prorated - perDay * lopDays).clamp(0, double.infinity);
    } else {
      perDay = amount;
      lopDays = 0;
      final weeklyOffDays =
          settings.dailyWageWeeklyOffPaid ? (counts[AttendanceStatus.weeklyOff] ?? 0) : 0;
      basePay = perDay * (payableUnits + weeklyOffDays);
    }

    final otRate = wage?.otHourlyRate ?? (perDay / 8);
    final otPay = otHours * otRate * settings.otMultiplier;

    final partyId = _store.parties
        .firstWhereOrNull((p) => p.linkedWorkerId == worker.id)
        ?.id;
    final ledger = partyId == null
        ? const <LedgerEntry>[]
        : (_store.ledgerEntries[partyId] ?? const <LedgerEntry>[])
            .where((e) => cycle.contains(e.date))
            .toList();

    final advances = ledger
        .where((e) => e.type == LedgerEntryType.advance)
        .fold(0.0, (s, e) => s + e.amount);
    final deductions = ledger
        .where((e) =>
            e.type == LedgerEntryType.fine ||
            e.type == LedgerEntryType.deduction)
        .fold(0.0, (s, e) => s + e.amount);

    final saved = _store.savedPayroll['${worker.id}_${cycle.key}'];

    return PayrollResult(
      workerId: worker.id,
      cycleKey: cycle.key,
      wageType: worker.wageType,
      counts: counts,
      otHours: otHours,
      eligibleDays: eligibleDays,
      perDay: perDay,
      lopDays: lopDays,
      basePay: basePay,
      otPay: otPay,
      advances: advances,
      deductions: deductions,
      lockedAt: saved?.lockedAt ??
          (_store.isCycleLocked(cycle.key) ? cycle.end : null),
      lockedBy: saved?.lockedBy ?? (_store.isCycleLocked(cycle.key) ? 'Owner' : null),
    );
  }

  int _workingDays(AttendanceCycle cycle) => cycle.days
      .where((d) => !_store.settings.isWeeklyOff(d))
      .length;
}
