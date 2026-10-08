import 'dart:math';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../core/roles.dart';
import '../../models/app_user.dart';
import '../../models/attendance_entry.dart';
import '../../models/business_settings.dart';
import '../../models/ledger.dart';
import '../../models/wage.dart';
import '../../models/worker.dart';

/// The single business every fake repository operates on. A constant rather
/// than something derived, because the fakes are intentionally single-tenant
/// (see `repository_providers.dart`) - there is exactly one [FakeStore] and
/// one business id for it to agree with.
const String demoBizId = 'biz-demo';

/// One seeded sign-in credential plus the membership document it logs into.
///
/// Shaped as a record-friendly typedef so `FakeAuthDirectory.seed` can accept
/// it without this file importing anything from `data/fakes/fake_auth_directory.dart`
/// - seed data describes fixtures, it does not depend on how a particular
/// fake chooses to store them.
typedef SeedAccount = ({String uid, String email, String password, AppUser user});

/// The demo business's two sign-ins: one admin, one normal user, so the
/// role-gated screens have something real to show without extra setup.
///
/// Credentials are deliberately simple and printed here in a doc comment
/// rather than hidden - this is fixture data for a login screen with no
/// Firebase behind it, not a real account.
///
///  * `owner@musterbooks.test` / `admin123` - admin, does everything.
///  * `supervisor@musterbooks.test` / `user123` - normal user, read-only.
List<SeedAccount> buildSeedAccounts({DateTime? now}) {
  final stamp = dateOnly(now ?? DateTime.now());
  return [
    (
      uid: 'owner-uid',
      email: 'owner@musterbooks.test',
      password: 'admin123',
      user: AppUser(
        id: 'owner-uid',
        bizId: demoBizId,
        email: 'owner@musterbooks.test',
        name: 'Owner',
        role: Role.admin,
        createdAt: stamp,
        updatedAt: stamp,
      ),
    ),
    (
      uid: 'user-uid',
      email: 'supervisor@musterbooks.test',
      password: 'user123',
      user: AppUser(
        id: 'user-uid',
        bizId: demoBizId,
        email: 'supervisor@musterbooks.test',
        name: 'Site Supervisor',
        role: Role.user,
        createdAt: stamp,
        updatedAt: stamp,
      ),
    ),
  ];
}

/// Everything the in-memory backend starts life with.
class SeedBundle {
  const SeedBundle({
    required this.settings,
    required this.workers,
    required this.wages,
    required this.attendance,
    required this.holidays,
    required this.parties,
    required this.ledgerEntries,
    required this.lockedCycleKeys,
  });

  final BusinessSettings settings;
  final List<Worker> workers;
  final Map<String, List<Wage>> wages;
  final Map<String, AttendanceEntry> attendance;
  final Map<String, Holiday> holidays;
  final List<LedgerParty> parties;
  final Map<String, List<LedgerEntry>> ledgerEntries;

  /// Cycles already paid out and frozen. Attendance in these is read-only.
  final Set<String> lockedCycleKeys;
}

/// Builds a believable small workshop: 12 people, both wage types, one
/// archived, one mid-cycle joiner, two Rameshes, six weeks of varied marks and
/// a handful of advances.
///
/// Deterministic for a given [today] so screenshots and tests are stable.
SeedBundle buildSeed({DateTime? today}) {
  final now = dateOnly(today ?? DateTime.now());
  const settings = BusinessSettings(
    weeklyOffDays: [DateTime.sunday],
    cycleStartDay: 1,
    salaryDivisor: SalaryDivisor.calendar,
    otMultiplier: 1.5,
    allowBackdateDays: 7,
  );
  final resolver = CycleResolver(cycleStartDay: settings.cycleStartDay);
  final thisCycle = resolver.cycleFor(now);
  final prevCycle = resolver.cycleFor(
    thisCycle.start.subtract(const Duration(days: 1)),
  );

  DateTime daysAgo(int n) => now.subtract(Duration(days: n));
  DateTime later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

  // A genuine mid-cycle joiner: inside the current cycle, but in the past.
  final midCycleJoin = later(thisCycle.start, daysAgo(6));
  final exitedOn = later(thisCycle.start, daysAgo(12));

  final specs = <_WorkerSpec>[
    _WorkerSpec('w01', 'Ramesh Kumar', 'RK-01', '9811012301',
        WageType.monthly, 18000, DateTime(now.year - 2, 4, 1)),
    _WorkerSpec('w02', 'Suresh Yadav', 'SY-02', '9811012302',
        WageType.daily, 650, DateTime(now.year - 1, 7, 15)),
    _WorkerSpec('w03', 'Anita Devi', 'AD-03', '9811012303',
        WageType.monthly, 14500, DateTime(now.year - 1, 1, 9)),
    // Same first name as w01 - this is why the code column exists.
    _WorkerSpec('w04', 'Ramesh Singh', 'RS-04', '9811012304',
        WageType.daily, 700, DateTime(now.year - 1, 11, 2)),
    _WorkerSpec('w05', 'Mohammed Irfan', 'MI-05', '9811012305',
        WageType.monthly, 22000, DateTime(now.year - 3, 2, 20)),
    _WorkerSpec('w06', 'Lakshmi Narayanan', 'LN-06', '9811012306',
        WageType.daily, 600, DateTime(now.year - 1, 5, 6)),
    _WorkerSpec('w07', 'Pooja Sharma', 'PS-07', '9811012307',
        WageType.monthly, 16500, midCycleJoin),
    _WorkerSpec('w08', 'Vijay Chauhan', 'VC-08', '9811012308',
        WageType.daily, 750, DateTime(now.year - 2, 9, 12)),
    _WorkerSpec('w09', 'Sunita Patil', 'SP-09', '9811012309',
        WageType.monthly, 15000, DateTime(now.year - 1, 3, 3)),
    _WorkerSpec('w10', 'Imran Khan', 'IK-10', '9811012310',
        WageType.daily, 620, DateTime(now.year - 1, 8, 21)),
    _WorkerSpec('w11', 'Deepak Mandal', 'DM-11', '9811012311',
        WageType.daily, 800, DateTime(now.year - 2, 6, 1)),
    // Archived: left the job, history must survive.
    _WorkerSpec('w12', 'Gopal Verma', 'GV-12', '9811012312',
        WageType.monthly, 12000, DateTime(now.year - 2, 10, 5),
        exitDate: exitedOn),
  ];

  final workers = <Worker>[];
  final wages = <String, List<Wage>>{};

  for (final s in specs) {
    workers.add(
      Worker(
        id: s.id,
        name: s.name,
        wageType: s.wageType,
        joiningDate: s.joining,
        phone: s.phone,
        code: s.code,
        exitDate: s.exitDate,
        archived: s.exitDate != null,
        createdAt: s.joining,
        updatedAt: s.exitDate ?? s.joining,
      ),
    );

    // Two workers carry a raise so the wage history screen has something to
    // show, and so it is obvious the old rate was preserved.
    final raiseFrom = DateTime(now.year, now.month - 3, 1);
    final hasRaise = (s.id == 'w01' || s.id == 'w02') &&
        raiseFrom.isAfter(s.joining);
    wages[s.id] = [
      if (hasRaise)
        Wage(
          id: '${s.id}_wage1',
          wageType: s.wageType,
          amount: s.amount - (s.wageType == WageType.monthly ? 1500 : 50),
          otHourlyRate: s.wageType == WageType.daily ? 70 : null,
          effectiveFrom: s.joining,
          effectiveTo: raiseFrom.subtract(const Duration(days: 1)),
        ),
      Wage(
        id: '${s.id}_wage${hasRaise ? 2 : 1}',
        wageType: s.wageType,
        amount: s.amount,
        otHourlyRate: s.wageType == WageType.daily ? 80 : null,
        effectiveFrom: hasRaise ? raiseFrom : s.joining,
      ),
    ];
  }

  // ---- Holidays -----------------------------------------------------------
  final holidays = <String, Holiday>{};
  void addHoliday(DateTime date, String name) {
    holidays[dateKeyOf(date)] = Holiday(date: dateOnly(date), name: name);
  }

  final pastHoliday = later(thisCycle.start, daysAgo(9));
  addHoliday(pastHoliday, 'Dussehra');
  addHoliday(daysAgo(25), 'Independence Day observance');
  addHoliday(now.add(const Duration(days: 11)), 'Diwali');

  // ---- Attendance ---------------------------------------------------------
  final rng = Random(20261007);
  final attendance = <String, AttendanceEntry>{};

  void put(Worker w, DateTime day, AttendanceStatus status, double ot) {
    final entry = AttendanceEntry(
      workerId: w.id,
      date: day,
      cycleKey: resolver.cycleKeyFor(day),
      status: status,
      otHours: ot,
      markedBy: 'Owner',
      markedAt: DateTime(day.year, day.month, day.day, 19, 30),
    );
    attendance[entry.id] = entry;
  }

  for (var back = 48; back >= 1; back--) {
    final day = daysAgo(back);
    final isWeeklyOff = settings.isWeeklyOff(day);
    final isHoliday = holidays.containsKey(dateKeyOf(day));

    for (final w in workers) {
      if (!w.isEmployedOn(day)) continue;

      // A deliberate sprinkle of genuinely unmarked days - the owner forgot.
      if (!isWeeklyOff && !isHoliday && rng.nextInt(100) < 3) continue;

      final ot = rng.nextInt(100) < 14 ? (rng.nextInt(100) < 60 ? 2.0 : 3.0) : 0.0;

      if (isWeeklyOff) {
        put(w, day, AttendanceStatus.weeklyOff, 0);
        continue;
      }
      if (isHoliday) {
        // Overtime can sit on a holiday - somebody came in to finish an order.
        put(w, day, AttendanceStatus.holiday, w.id == 'w02' ? 4 : 0);
        continue;
      }

      final roll = rng.nextInt(100);
      final status = switch (roll) {
        < 72 => AttendanceStatus.present,
        < 79 when w.wageType == WageType.daily => AttendanceStatus.doubleShift,
        < 79 => AttendanceStatus.present,
        < 86 => AttendanceStatus.absent,
        < 92 => AttendanceStatus.halfDay,
        < 96 => AttendanceStatus.paidLeave,
        _ => AttendanceStatus.unpaidLeave,
      };
      put(w, day, status, ot);
    }
  }

  // Today starts mostly unmarked on purpose: the owner opens the app to do it.
  for (final id in ['w01', 'w03', 'w05']) {
    final w = workers.firstWhere((e) => e.id == id);
    if (w.isEmployedOn(now)) {
      put(
        w,
        now,
        settings.isWeeklyOff(now)
            ? AttendanceStatus.weeklyOff
            : AttendanceStatus.present,
        id == 'w05' ? 2 : 0,
      );
    }
  }

  // ---- Ledger -------------------------------------------------------------
  final parties = <LedgerParty>[];
  final ledgerEntries = <String, List<LedgerEntry>>{};

  void addEntry(
    String partyId,
    LedgerEntryType type,
    double amount,
    DateTime date, {
    String? note,
    LedgerPartyType partyType = LedgerPartyType.worker,
  }) {
    ledgerEntries.putIfAbsent(partyId, () => <LedgerEntry>[]).add(
          LedgerEntry(
            id: '${partyId}_e${ledgerEntries[partyId]!.length + 1}',
            partyId: partyId,
            type: type,
            amount: amount,
            direction: type.directionFor(partyType),
            date: dateOnly(date),
            note: note,
            createdAt: dateOnly(date),
          ),
        );
  }

  for (final w in workers) {
    final partyId = 'lp_${w.id}';
    final seedEntries = <void Function()>[
      if (w.id == 'w01') ...[
        () => addEntry(partyId, LedgerEntryType.advance, 5000, daysAgo(22),
            note: 'Advance for daughter school fees'),
        () => addEntry(partyId, LedgerEntryType.payment, 3000, daysAgo(8),
            note: 'Part payment in cash'),
      ],
      if (w.id == 'w02') ...[
        () => addEntry(partyId, LedgerEntryType.advance, 2500, daysAgo(18)),
        () => addEntry(partyId, LedgerEntryType.fine, 300, daysAgo(11),
            note: 'Broke two tiles'),
      ],
      if (w.id == 'w05')
        () => addEntry(partyId, LedgerEntryType.advance, 8000, daysAgo(30),
            note: 'Festival advance'),
      if (w.id == 'w08') ...[
        () => addEntry(partyId, LedgerEntryType.deduction, 450, daysAgo(14),
            note: 'Tool replacement'),
        () => addEntry(partyId, LedgerEntryType.advance, 1200, daysAgo(4)),
      ],
    ];
    for (final f in seedEntries) {
      f();
    }

    final list = ledgerEntries[partyId] ?? const <LedgerEntry>[];
    parties.add(
      LedgerParty(
        id: partyId,
        partyType: LedgerPartyType.worker,
        name: w.name,
        balance: list.fold(0.0, (sum, e) => sum + e.signedAmount),
        linkedWorkerId: w.id,
        updatedAt: now,
      ),
    );
  }

  // Two suppliers, to prove the ledger screen is party-type generic.
  for (final (i, name) in ['Sharma Hardware', 'Nagpal Cement Depot'].indexed) {
    final partyId = 'sp_${i + 1}';
    addEntry(partyId, LedgerEntryType.bill, 18500, daysAgo(21),
        partyType: LedgerPartyType.supplier,
        note: 'Invoice 4417');
    addEntry(partyId, LedgerEntryType.payment, 10000, daysAgo(9),
        partyType: LedgerPartyType.supplier,
        note: 'NEFT');
    final list = ledgerEntries[partyId]!;
    parties.add(
      LedgerParty(
        id: partyId,
        partyType: LedgerPartyType.supplier,
        name: name,
        balance: list.fold(0.0, (sum, e) => sum + e.signedAmount),
        updatedAt: now,
      ),
    );
  }

  return SeedBundle(
    settings: settings,
    workers: workers,
    wages: wages,
    attendance: attendance,
    holidays: holidays,
    parties: parties,
    ledgerEntries: ledgerEntries,
    // Last cycle has been paid and frozen.
    lockedCycleKeys: {prevCycle.key},
  );
}

class _WorkerSpec {
  const _WorkerSpec(
    this.id,
    this.name,
    this.code,
    this.phone,
    this.wageType,
    this.amount,
    this.joining, {
    this.exitDate,
  });

  final String id;
  final String name;
  final String code;
  final String phone;
  final WageType wageType;
  final double amount;
  final DateTime joining;
  final DateTime? exitDate;
}
