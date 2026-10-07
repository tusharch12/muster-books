import '../core/enums.dart';
import '../models/attendance_entry.dart';
import '../models/business_settings.dart';
import '../models/ledger.dart';
import '../models/payroll_result.dart';
import '../models/wage.dart';
import '../models/worker.dart';

/// Who is signed in, and which business they are operating on.
class Session {
  const Session({
    required this.uid,
    required this.bizId,
    this.displayName,
  });

  final String uid;
  final String bizId;
  final String? displayName;

  /// Stamped onto `markedBy` / `editedBy` / `lockedBy`.
  String get actor => displayName?.isNotEmpty == true ? displayName! : uid;
}

abstract class SessionRepository {
  Stream<Session?> watchSession();
  Future<Session> signIn();
  Future<void> signOut();
}

abstract class WorkerRepository {
  Stream<List<Worker>> watchWorkers({bool includeArchived = false});
  Future<List<Worker>> getWorkers({bool includeArchived = false});
  Future<Worker?> getWorker(String id);

  /// Creates the worker together with their opening wage, so a worker can
  /// never exist without a rate.
  Future<String> addWorker(Worker worker, {required Wage openingWage});

  Future<void> updateWorker(Worker worker);

  /// Sets the exit date and archives. Never deletes - payroll history must
  /// survive.
  Future<void> archiveWorker(String id, {required DateTime exitDate});

  /// Duplicate detection before adding someone twice.
  Future<List<Worker>> findByPhone(String phone);

  Stream<List<Wage>> watchWages(String workerId);
  Future<List<Wage>> getWages(String workerId);

  /// Appends a new rate and closes the previous one's [Wage.effectiveTo].
  /// Must never overwrite an existing rate's amount.
  Future<void> addWage(String workerId, Wage wage);

  /// The rate covering [date], or null if the worker had none then.
  Future<Wage?> wageOn(String workerId, DateTime date);
}

abstract class AttendanceRepository {
  Stream<List<AttendanceEntry>> watchDay(DateTime date);
  Future<List<AttendanceEntry>> getDay(DateTime date);
  Future<List<AttendanceEntry>> getCycle(String cycleKey);
  Future<List<AttendanceEntry>> getWorkerCycle(
    String workerId,
    String cycleKey,
  );

  /// Writes one mark. Writes an [AttendanceLog] too when overwriting an
  /// existing mark.
  Future<void> mark(AttendanceEntry entry, {String? reason});

  /// Batched write for "Mark All Present" and its corrections.
  Future<void> markBulk(List<AttendanceEntry> entries, {String? reason});

  /// Removes a mark, returning the day to "not marked".
  Future<void> clearMark(
    String workerId,
    DateTime date, {
    required String by,
    String? reason,
  });

  Stream<List<AttendanceLog>> watchLogs({String? workerId, String? dateKey});
}

abstract class SettingsRepository {
  Stream<BusinessSettings> watchSettings();
  Future<BusinessSettings> getSettings();
  Future<void> saveSettings(BusinessSettings settings);
}

abstract class HolidayRepository {
  Stream<List<Holiday>> watchHolidays({required DateTime from, required DateTime to});
  Future<List<Holiday>> getHolidays({required DateTime from, required DateTime to});
  Future<void> upsertHoliday(Holiday holiday);
  Future<void> deleteHoliday(DateTime date);
}

/// Serves worker advances now and supplier accounts later, discriminated by
/// [LedgerPartyType]. Balances are always recomputed from entries inside a
/// transaction - never written independently.
abstract class LedgerRepository {
  Stream<List<LedgerParty>> watchParties(LedgerPartyType type);
  Future<LedgerParty?> getParty(String id);

  /// Creates the worker's ledger account if it does not exist yet, and
  /// returns its id.
  Future<String> ensureWorkerParty(Worker worker);

  Future<String> addParty(LedgerParty party);

  Stream<List<LedgerEntry>> watchEntries(
    String partyId, {
    DateTime? from,
    DateTime? to,
  });

  Future<List<LedgerEntry>> getEntries(
    String partyId, {
    DateTime? from,
    DateTime? to,
  });

  Future<void> addEntry(LedgerEntry entry);
  Future<void> deleteEntry(String partyId, String entryId);
}

abstract class PayrollRepository {
  Future<PayrollResult?> getSaved(String workerId, String cycleKey);
  Stream<List<PayrollResult>> watchCycle(String cycleKey);
  Future<bool> isLocked(String workerId, String cycleKey);

  /// Freezes the cycle and records who did it.
  Future<void> lock(PayrollResult result, {required String by});

  /// Admin override. Always audited - a reason is required.
  Future<void> unlock(
    String workerId,
    String cycleKey, {
    required String by,
    required String reason,
  });
}
