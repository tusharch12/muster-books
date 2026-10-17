import 'package:collection/collection.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../core/roles.dart';
import '../../models/app_user.dart';
import '../../models/attendance_entry.dart';
import '../../models/bill.dart';
import '../../models/business_settings.dart';
import '../../models/ledger.dart';
import '../../models/payroll_result.dart';
import '../../models/wage.dart';
import '../../models/worker.dart';
import '../../repositories/repositories.dart';
import 'fake_auth_directory.dart';
import 'fake_store.dart';

/// In-memory implementations of every repository interface.
///
/// They exist so the app runs, is clickable end to end and is testable with no
/// Firebase project at all. The Firestore versions are swapped in at the
/// `ProviderScope` level; no widget knows the difference.
///
/// Thin wrapper over [FakeAuthDirectory], which does the actual bookkeeping.
/// The directory is shared with [FakeUserRepository] (same provider), because
/// both read and write the same uid-keyed membership list in the real app.
class FakeSessionRepository implements SessionRepository {
  FakeSessionRepository(this._directory);

  final FakeAuthDirectory _directory;

  @override
  Stream<Session?> watchSession() => _directory.watchSession();

  @override
  Future<Session> signUpFirstAdmin({
    required String email,
    required String password,
    required String name,
    String? businessName,
  }) =>
      _directory.signUpFirstAdmin(
        email: email,
        password: password,
        name: name,
        businessName: businessName,
      );

  @override
  Future<Session> signIn({required String email, required String password}) =>
      _directory.signIn(email: email, password: password);

  @override
  Future<void> signOut() => _directory.signOut();
}

/// In-memory [UserRepository], scoped to one business's slice of the shared
/// [FakeAuthDirectory].
class FakeUserRepository implements UserRepository {
  FakeUserRepository(this._directory, {required this.bizId});

  final FakeAuthDirectory _directory;
  final String bizId;

  @override
  Stream<List<AppUser>> watchUsers() => _directory.watchUsers(bizId);

  @override
  Future<List<AppUser>> getUsers() async => _directory.usersFor(bizId);

  @override
  Future<AppUser> addUser({
    required String email,
    required String password,
    required String name,
    required Role role,
  }) =>
      _directory.addUser(
        bizId: bizId,
        email: email,
        password: password,
        name: name,
        role: role,
      );

  @override
  Future<void> changeRole(String uid, Role role) =>
      _directory.changeRole(bizId, uid, role);

  @override
  Future<void> removeUser(String uid) => _directory.removeUser(bizId, uid);
}

class FakeWorkerRepository implements WorkerRepository {
  FakeWorkerRepository(this._store);

  final FakeStore _store;

  List<Worker> _read(bool includeArchived) {
    final list = _store.workers
        .where((w) => includeArchived || !w.archived)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  @override
  Stream<List<Worker>> watchWorkers({bool includeArchived = false}) =>
      _store.workerTick.watch(() => _read(includeArchived));

  @override
  Future<List<Worker>> getWorkers({bool includeArchived = false}) async =>
      _read(includeArchived);

  @override
  Future<Worker?> getWorker(String id) async =>
      _store.workers.firstWhereOrNull((w) => w.id == id);

  @override
  Future<String> addWorker(Worker worker, {required Wage openingWage}) async {
    final id = worker.id.isEmpty
        ? 'w${DateTime.now().microsecondsSinceEpoch}'
        : worker.id;
    final created = Worker(
      id: id,
      name: worker.name,
      wageType: worker.wageType,
      joiningDate: worker.joiningDate,
      phone: worker.phone,
      code: worker.code,
      photoUrl: worker.photoUrl,
      exitDate: worker.exitDate,
      archived: worker.archived,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _store.workers.add(created);
    _store.wages[id] = [
      Wage(
        id: '${id}_wage1',
        wageType: openingWage.wageType,
        amount: openingWage.amount,
        otHourlyRate: openingWage.otHourlyRate,
        effectiveFrom: openingWage.effectiveFrom,
      ),
    ];
    _store.workerTick.bump();
    _store.wageTick.bump();
    return id;
  }

  @override
  Future<void> updateWorker(Worker worker) async {
    final i = _store.workers.indexWhere((w) => w.id == worker.id);
    if (i < 0) return;
    _store.workers[i] = worker.copyWith(updatedAt: DateTime.now());
    _store.workerTick.bump();
  }

  @override
  Future<void> archiveWorker(String id, {required DateTime exitDate}) async {
    final i = _store.workers.indexWhere((w) => w.id == id);
    if (i < 0) return;
    _store.workers[i] = _store.workers[i].copyWith(
      exitDate: dateOnly(exitDate),
      archived: true,
      updatedAt: DateTime.now(),
    );
    _store.workerTick.bump();
  }

  @override
  Future<List<Worker>> findByPhone(String phone) async {
    final needle = phone.replaceAll(RegExp(r'\D'), '');
    if (needle.isEmpty) return const [];
    return _store.workers
        .where((w) => (w.phone ?? '').replaceAll(RegExp(r'\D'), '') == needle)
        .toList();
  }

  List<Wage> _wagesOf(String workerId) {
    final list = [...?_store.wages[workerId]]
      ..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));
    return list;
  }

  @override
  Stream<List<Wage>> watchWages(String workerId) =>
      _store.wageTick.watch(() => _wagesOf(workerId));

  @override
  Future<List<Wage>> getWages(String workerId) async => _wagesOf(workerId);

  @override
  Future<void> addWage(String workerId, Wage wage) async {
    final list = _store.wages.putIfAbsent(workerId, () => <Wage>[]);
    final from = dateOnly(wage.effectiveFrom);

    // Append-only: close the open rate rather than editing its amount.
    for (var i = 0; i < list.length; i++) {
      final existing = list[i];
      if (existing.effectiveTo == null &&
          !existing.effectiveFrom.isAfter(from)) {
        list[i] = Wage(
          id: existing.id,
          wageType: existing.wageType,
          amount: existing.amount,
          otHourlyRate: existing.otHourlyRate,
          effectiveFrom: existing.effectiveFrom,
          effectiveTo: from.subtract(const Duration(days: 1)),
        );
      }
    }
    list.add(
      Wage(
        id: wage.id.isEmpty
            ? '${workerId}_wage${list.length + 1}'
            : wage.id,
        wageType: wage.wageType,
        amount: wage.amount,
        otHourlyRate: wage.otHourlyRate,
        effectiveFrom: from,
      ),
    );
    _store.wageTick.bump();
  }

  @override
  Future<Wage?> wageOn(String workerId, DateTime date) async =>
      _wagesOf(workerId).firstWhereOrNull((w) => w.coversDate(date));
}

class FakeAttendanceRepository implements AttendanceRepository {
  FakeAttendanceRepository(this._store);

  final FakeStore _store;

  @override
  Stream<List<AttendanceEntry>> watchDay(DateTime date) {
    final d = dateOnly(date);
    return _store.attendanceTick.watch(() => _store.entriesForDay(d));
  }

  @override
  Future<List<AttendanceEntry>> getDay(DateTime date) async =>
      _store.entriesForDay(dateOnly(date));

  @override
  Future<List<AttendanceEntry>> getCycle(String cycleKey) async =>
      _store.entriesForCycle(cycleKey);

  @override
  Future<List<AttendanceEntry>> getWorkerCycle(
    String workerId,
    String cycleKey,
  ) async =>
      _store
          .entriesForCycle(cycleKey)
          .where((e) => e.workerId == workerId)
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));

  void _writeOne(AttendanceEntry entry, String? reason) {
    if (_store.isCycleLocked(entry.cycleKey)) {
      throw StateError(
        'The ${entry.cycleKey} cycle is locked. Unlock it before editing.',
      );
    }
    final existing = _store.attendance[entry.id];
    if (existing != null) {
      // Identical re-mark: leave the object alone so nothing rebuilds.
      if (existing.status == entry.status &&
          existing.otHours == entry.otHours &&
          existing.note == entry.note) {
        return;
      }
      _store.attendance[entry.id] = entry.copyWith(
        editedBy: entry.markedBy,
        editedAt: DateTime.now(),
        editCount: existing.editCount + 1,
      );
      _store.logs.add(
        AttendanceLog(
          id: '${entry.id}_${_store.logs.length + 1}',
          workerId: entry.workerId,
          dateKey: entry.dateKey,
          oldStatus: existing.status,
          newStatus: entry.status,
          changedBy: entry.markedBy,
          changedAt: DateTime.now(),
          reason: reason,
        ),
      );
    } else {
      _store.attendance[entry.id] = entry;
    }
  }

  @override
  Future<void> mark(AttendanceEntry entry, {String? reason}) async {
    _writeOne(entry, reason);
    _store.attendanceTick.bump();
  }

  @override
  Future<void> markBulk(
    List<AttendanceEntry> entries, {
    String? reason,
  }) async {
    for (final e in entries) {
      _writeOne(e, reason);
    }
    _store.attendanceTick.bump();
  }

  @override
  Future<void> clearMark(
    String workerId,
    DateTime date, {
    required String by,
    String? reason,
  }) async {
    final id = AttendanceEntry.docIdFor(workerId, date);
    final existing = _store.attendance.remove(id);
    if (existing != null) {
      _store.logs.add(
        AttendanceLog(
          id: '${id}_${_store.logs.length + 1}',
          workerId: workerId,
          dateKey: dateKeyOf(date),
          oldStatus: existing.status,
          newStatus: existing.status,
          changedBy: by,
          changedAt: DateTime.now(),
          reason: reason ?? 'Mark cleared',
        ),
      );
    }
    _store.attendanceTick.bump();
  }

  @override
  Stream<List<AttendanceLog>> watchLogs({String? workerId, String? dateKey}) =>
      _store.attendanceTick.watch(
        () => _store.logs
            .where((l) =>
                (workerId == null || l.workerId == workerId) &&
                (dateKey == null || l.dateKey == dateKey))
            .toList()
          ..sort((a, b) => b.changedAt.compareTo(a.changedAt)),
      );
}

class FakeSettingsRepository implements SettingsRepository {
  FakeSettingsRepository(this._store);

  final FakeStore _store;

  @override
  Stream<BusinessSettings> watchSettings() =>
      _store.settingsTick.watch(() => _store.settings);

  @override
  Future<BusinessSettings> getSettings() async => _store.settings;

  @override
  Future<void> saveSettings(BusinessSettings settings) async {
    _store.settings = settings;
    _store.settingsTick.bump();
    // The cycle definition may have moved, so anything cycle-keyed is stale.
    _store.attendanceTick.bump();
  }
}

class FakeHolidayRepository implements HolidayRepository {
  FakeHolidayRepository(this._store);

  final FakeStore _store;

  List<Holiday> _read(DateTime from, DateTime to) {
    final lo = dateOnly(from);
    final hi = dateOnly(to);
    return _store.holidays.values
        .where((h) => !h.date.isBefore(lo) && !h.date.isAfter(hi))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  @override
  Stream<List<Holiday>> watchHolidays({
    required DateTime from,
    required DateTime to,
  }) =>
      _store.holidayTick.watch(() => _read(from, to));

  @override
  Future<List<Holiday>> getHolidays({
    required DateTime from,
    required DateTime to,
  }) async =>
      _read(from, to);

  @override
  Future<void> upsertHoliday(Holiday holiday) async {
    _store.holidays[dateKeyOf(holiday.date)] = holiday;
    _store.holidayTick.bump();
  }

  @override
  Future<void> deleteHoliday(DateTime date) async {
    _store.holidays.remove(dateKeyOf(date));
    _store.holidayTick.bump();
  }
}

class FakeLedgerRepository implements LedgerRepository {
  FakeLedgerRepository(this._store);

  final FakeStore _store;

  List<LedgerParty> _parties(LedgerPartyType type) => _store.parties
      .where((p) => p.partyType == type)
      .map(
        (p) => LedgerParty(
          id: p.id,
          partyType: p.partyType,
          name: p.name,
          balance: _store.balanceOf(p.id),
          linkedWorkerId: p.linkedWorkerId,
          updatedAt: p.updatedAt,
        ),
      )
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @override
  Stream<List<LedgerParty>> watchParties(LedgerPartyType type) =>
      _store.ledgerTick.watch(() => _parties(type));

  @override
  Future<LedgerParty?> getParty(String id) async {
    final p = _store.parties.firstWhereOrNull((e) => e.id == id);
    if (p == null) return null;
    return LedgerParty(
      id: p.id,
      partyType: p.partyType,
      name: p.name,
      balance: _store.balanceOf(p.id),
      linkedWorkerId: p.linkedWorkerId,
      updatedAt: p.updatedAt,
    );
  }

  @override
  Future<String> ensureWorkerParty(Worker worker) async {
    final existing =
        _store.parties.firstWhereOrNull((p) => p.linkedWorkerId == worker.id);
    if (existing != null) return existing.id;
    final id = 'lp_${worker.id}';
    _store.parties.add(
      LedgerParty(
        id: id,
        partyType: LedgerPartyType.worker,
        name: worker.name,
        linkedWorkerId: worker.id,
        updatedAt: DateTime.now(),
      ),
    );
    _store.ledgerTick.bump();
    return id;
  }

  @override
  Future<String> addParty(LedgerParty party) async {
    final id = party.id.isEmpty
        ? 'p${DateTime.now().microsecondsSinceEpoch}'
        : party.id;
    _store.parties.add(
      LedgerParty(
        id: id,
        partyType: party.partyType,
        name: party.name,
        linkedWorkerId: party.linkedWorkerId,
        updatedAt: DateTime.now(),
      ),
    );
    _store.ledgerTick.bump();
    return id;
  }

  List<LedgerEntry> _entries(String partyId, DateTime? from, DateTime? to) {
    final list = [...?_store.ledgerEntries[partyId]].where((e) {
      if (from != null && e.date.isBefore(dateOnly(from))) return false;
      if (to != null && e.date.isAfter(dateOnly(to))) return false;
      return true;
    }).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  @override
  Stream<List<LedgerEntry>> watchEntries(
    String partyId, {
    DateTime? from,
    DateTime? to,
  }) =>
      _store.ledgerTick.watch(() => _entries(partyId, from, to));

  @override
  Future<List<LedgerEntry>> getEntries(
    String partyId, {
    DateTime? from,
    DateTime? to,
  }) async =>
      _entries(partyId, from, to);

  @override
  Future<void> addEntry(LedgerEntry entry) async {
    final list =
        _store.ledgerEntries.putIfAbsent(entry.partyId, () => <LedgerEntry>[]);
    list.add(
      LedgerEntry(
        id: entry.id.isEmpty
            ? '${entry.partyId}_e${list.length + 1}'
            : entry.id,
        partyId: entry.partyId,
        type: entry.type,
        amount: entry.amount,
        direction: entry.direction,
        date: dateOnly(entry.date),
        note: entry.note,
        refType: entry.refType,
        refId: entry.refId,
        createdAt: DateTime.now(),
        paymentMode: entry.paymentMode,
      ),
    );
    _store.ledgerTick.bump();
  }

  /// Refuses a bill-backed entry outright - see the doc comment on
  /// [LedgerRepository.deleteEntry]: once a bill posts its entry, the only
  /// correction available is [voidEntry]/`BillRepository.voidBill`, never a
  /// delete that would desync the two.
  @override
  Future<void> deleteEntry(String partyId, String entryId) async {
    final entry = _store.ledgerEntries[partyId]
        ?.firstWhereOrNull((e) => e.id == entryId);
    if (entry != null && entry.refType == 'bill') {
      throw StateError(
        'Entry $entryId backs a bill and cannot be deleted - void the bill '
        'instead.',
      );
    }
    _store.ledgerEntries[partyId]?.removeWhere((e) => e.id == entryId);
    _store.ledgerTick.bump();
  }

  /// Marks the entry voided and, if it backs a [Bill] (`refType == 'bill'`),
  /// voids that bill too in the same synchronous pass - there is no `await`
  /// between the two writes below, so nothing else can observe the entry as
  /// voided while the bill still reads as posted, or vice versa. The cached
  /// [LedgerParty.balance] needs no separate adjustment: `FakeStore.balanceOf`
  /// re-sums every non-voided entry on every read, so it reflects the void
  /// the instant [LedgerRepository.watchParties] or [getParty] is next read.
  @override
  Future<void> voidEntry(
    String partyId,
    String entryId, {
    required String by,
    required String reason,
  }) async {
    final list = _store.ledgerEntries[partyId];
    if (list == null) return;
    final i = list.indexWhere((e) => e.id == entryId);
    if (i < 0) return;
    final entry = list[i];
    if (entry.isVoided) return;

    final voidedAt = DateTime.now();
    list[i] = LedgerEntry(
      id: entry.id,
      partyId: entry.partyId,
      type: entry.type,
      amount: entry.amount,
      direction: entry.direction,
      date: entry.date,
      note: entry.note,
      refType: entry.refType,
      refId: entry.refId,
      createdAt: entry.createdAt,
      paymentMode: entry.paymentMode,
      voidedAt: voidedAt,
      voidedBy: by,
      voidReason: reason,
    );

    if (entry.refType == 'bill' && entry.refId != null) {
      final bill = _store.bills[entry.refId];
      if (bill != null && !bill.isVoided) {
        _store.bills[entry.refId!] = bill.copyWith(
          voidedAt: voidedAt,
          voidedBy: by,
          voidReason: reason,
        );
      }
    }

    _store.ledgerTick.bump();
    _store.billTick.bump();
  }
}

/// In-memory [BillRepository]. See `FakeStore.bills`'s doc comment for the
/// one convention this leans on: a bill's backing [LedgerEntry] always shares
/// its id, so voiding either side can find the other with no secondary
/// index.
class FakeBillRepository implements BillRepository {
  FakeBillRepository(this._store);

  final FakeStore _store;

  List<Bill> _billsFor(String partyId) => _store.bills.values
      .where((b) => b.partyId == partyId)
      .toList()
    ..sort((a, b) => b.billNumber.compareTo(a.billNumber));

  @override
  Stream<List<Bill>> watchBills(String partyId) =>
      _store.billTick.watch(() => _billsFor(partyId));

  @override
  Future<List<Bill>> getBills(String partyId) async => _billsFor(partyId);

  @override
  Future<Bill?> getBill(String id) async => _store.bills[id];

  /// See [BillRepository.watchRecentBills]'s doc comment. Unlike
  /// [_billsFor], not scoped to a single party - sorts the whole store by
  /// [Bill.billNumber] (one global counter, so this is already newest-first
  /// across every party) and drops voided bills before applying [limit].
  @override
  Stream<List<Bill>> watchRecentBills({int limit = 5}) =>
      _store.billTick.watch(() {
        final bills = _store.bills.values.where((b) => !b.isVoided).toList()
          ..sort((a, b) => b.billNumber.compareTo(a.billNumber));
        return bills.take(limit).toList(growable: false);
      });

  /// Claims the next number off `FakeStore.billCounter`, creates the [Bill],
  /// and - unless [Bill.isWalkIn] - posts its one backing [LedgerEntry], all
  /// synchronously, with no `await` in between, which is what keeps two
  /// "concurrent" calls from ever claiming the same number in a
  /// single-threaded isolate (see `FakeStore.billCounter`'s doc comment). A
  /// walk-in bill has no party to validate or post an entry against - see
  /// that getter's doc comment.
  @override
  Future<String> createBill(Bill bill) async {
    final party = bill.partyId == null
        ? null
        : _store.parties.firstWhereOrNull((p) => p.id == bill.partyId);
    if (bill.partyId != null && party == null) {
      throw StateError(
        'Ledger party ${bill.partyId} does not exist. Add the party before '
        'billing it.',
      );
    }

    _store.billCounter += 1;
    final billNumber = _store.billCounter;
    final id = 'bill_$billNumber';

    final created = Bill(
      id: id,
      partyId: bill.partyId,
      billNumber: billNumber,
      date: dateOnly(bill.date),
      lineItems: bill.lineItems,
      discount: bill.discount,
      gstin: bill.gstin,
      gstPercent: bill.gstPercent,
      externalReference: bill.externalReference,
      customerName: bill.customerName,
      customerPhone: bill.customerPhone,
      note: bill.note,
      createdAt: DateTime.now(),
      createdBy: bill.createdBy,
    );

    // A discount larger than what it is applied against makes either a
    // line's `netAmount` or the bill's `subtotalAfterDiscount` (and so
    // `total`) negative. Posted verbatim, that would invert the ledger
    // direction - an over-discounted SALE would read as REDUCING what the
    // customer owes instead of charging them a smaller amount. Reject rather
    // than clamp: clamping would silently charge a different figure than
    // what was typed, with no indication to the person who typed it. Found
    // by the billing acceptance test suite before any real bill could hit
    // this path.
    //
    // Checked line-by-line first, then at the bill level, so the thrown
    // message can say *which* discount - an item's or the bill's - is the
    // one that is too large, rather than only reporting the end result.
    for (final line in created.lineItems) {
      if (line.netAmount < 0) {
        throw StateError(
          'Line "${line.description}"\'s own discount '
          '(₹${line.discount?.amountOff(line.grossAmount)}) exceeds that '
          'line\'s amount (₹${line.grossAmount}). Reduce this line\'s '
          'discount before posting.',
        );
      }
    }
    if (created.subtotalAfterDiscount < 0) {
      throw StateError(
        'The bill discount (₹${created.discount?.amountOff(created.itemSubtotal)}) '
        'exceeds the item subtotal (₹${created.itemSubtotal}). Reduce the '
        'bill discount before posting.',
      );
    }
    if (created.total < 0) {
      throw StateError(
        'This bill\'s total (₹${created.total}) is negative. Reduce the '
        'discount or GST before posting.',
      );
    }

    _store.bills[id] = created;

    if (party != null) {
      final direction = LedgerEntryType.bill.directionFor(party.partyType);
      _store.ledgerEntries.putIfAbsent(party.id, () => <LedgerEntry>[]).add(
            LedgerEntry(
              id: id,
              partyId: party.id,
              type: LedgerEntryType.bill,
              amount: created.total,
              direction: direction,
              date: created.date,
              refType: 'bill',
              refId: id,
              createdAt: DateTime.now(),
            ),
          );
      _store.ledgerTick.bump();
    }

    _store.billTick.bump();
    return id;
  }

  /// Voids [id] and its linked entry together, synchronously - see
  /// [FakeLedgerRepository.voidEntry]'s doc comment for why no `await`
  /// between the two writes is what makes this one atomic unit here. A
  /// walk-in bill ([Bill.isWalkIn]) has no linked entry - voiding one only
  /// ever marks the bill itself.
  @override
  Future<void> voidBill(
    String id, {
    required String by,
    required String reason,
  }) async {
    final bill = _store.bills[id];
    if (bill == null || bill.isVoided) return;

    final voidedAt = DateTime.now();
    _store.bills[id] =
        bill.copyWith(voidedAt: voidedAt, voidedBy: by, voidReason: reason);

    if (bill.partyId == null) {
      _store.billTick.bump();
      return;
    }

    final list = _store.ledgerEntries[bill.partyId];
    final i = list?.indexWhere((e) => e.id == id) ?? -1;
    if (list != null && i >= 0 && !list[i].isVoided) {
      final entry = list[i];
      list[i] = LedgerEntry(
        id: entry.id,
        partyId: entry.partyId,
        type: entry.type,
        amount: entry.amount,
        direction: entry.direction,
        date: entry.date,
        note: entry.note,
        refType: entry.refType,
        refId: entry.refId,
        createdAt: entry.createdAt,
        paymentMode: entry.paymentMode,
        voidedAt: voidedAt,
        voidedBy: by,
        voidReason: reason,
      );
    }

    _store.billTick.bump();
    _store.ledgerTick.bump();
  }
}

class FakePayrollRepository implements PayrollRepository {
  FakePayrollRepository(this._store);

  final FakeStore _store;

  @override
  Future<PayrollResult?> getSaved(String workerId, String cycleKey) async =>
      _store.savedPayroll['${workerId}_$cycleKey'];

  @override
  Stream<List<PayrollResult>> watchCycle(String cycleKey) =>
      _store.payrollTick.watch(() {
        final saved = _store.savedPayroll.values
            .where((r) => r.cycleKey == cycleKey)
            .toList();
        if (saved.isNotEmpty || !_store.isCycleLocked(cycleKey)) return saved;
        // The seed marks whole cycles as paid-and-frozen without storing a
        // computed result for each worker. Surface that through the interface
        // so the UI only ever asks "is anything in this cycle locked?".
        return [
          for (final w in _store.workers)
            PayrollResult(
              workerId: w.id,
              cycleKey: cycleKey,
              wageType: w.wageType,
              counts: const {},
              otHours: 0,
              eligibleDays: 0,
              perDay: 0,
              lopDays: 0,
              basePay: 0,
              otPay: 0,
              advances: 0,
              deductions: 0,
              lockedAt: DateTime.now(),
              lockedBy: 'Owner',
            ),
        ];
      });

  @override
  Future<bool> isLocked(String workerId, String cycleKey) async =>
      _store.isCycleLocked(cycleKey) ||
      (_store.savedPayroll['${workerId}_$cycleKey']?.isLocked ?? false);

  @override
  Future<void> lock(PayrollResult result, {required String by}) async {
    _store.savedPayroll[result.id] = result.copyWith(
      lockedAt: DateTime.now(),
      lockedBy: by,
    );
    _store.lockedCycleKeys.add(result.cycleKey);
    _store.payrollTick.bump();
    _store.attendanceTick.bump();
  }

  @override
  Future<void> unlock(
    String workerId,
    String cycleKey, {
    required String by,
    required String reason,
  }) async {
    _store.savedPayroll.remove('${workerId}_$cycleKey');
    _store.lockedCycleKeys.remove(cycleKey);
    _store.payrollTick.bump();
    _store.attendanceTick.bump();
  }
}
