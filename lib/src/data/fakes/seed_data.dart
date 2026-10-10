import 'dart:math';

import '../../core/attendance_cycle.dart';
import '../../core/discount.dart';
import '../../core/enums.dart';
import '../../core/roles.dart';
import '../../models/app_user.dart';
import '../../models/attendance_entry.dart';
import '../../models/bill.dart';
import '../../models/bill_line_item.dart';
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
    required this.bills,
    required this.billCounter,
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

  /// Keyed by bill id, so a bill's backing [LedgerEntry] can share the id -
  /// see `FakeStore.bills`.
  final Map<String, Bill> bills;

  /// Wherever the seed's bill numbering left off, so a bill posted through
  /// the running app never collides with a seeded `billNumber`.
  final int billCounter;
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
    PaymentMode? paymentMode,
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
            paymentMode: paymentMode,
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
        balance: _liveBalance(list),
        linkedWorkerId: w.id,
        updatedAt: now,
      ),
    );
  }

  // ---- Bills - customer sales invoices and supplier purchase bills --------
  //
  // One shared counter, the same way `FakeBillRepository`/
  // `FirebaseBillRepository` claim a single per-business sequence regardless
  // of which party a bill is raised against (see `Bill.billNumber`'s doc
  // comment).
  final bills = <String, Bill>{};
  var billNumber = 0;

  Bill addBill(
    String partyId,
    LedgerPartyType partyType,
    DateTime date,
    List<BillLineItem> lineItems, {
    Discount? discount,
    String? gstin,
    double? gstPercent,
    String? note,
    String createdBy = 'Owner',
    bool voided = false,
    String? voidReason,
  }) {
    billNumber += 1;
    final id = 'bill_$billNumber';
    final posted = dateOnly(date);
    final voidedAt = voided ? posted.add(const Duration(days: 1)) : null;

    final bill = Bill(
      id: id,
      partyId: partyId,
      billNumber: billNumber,
      date: posted,
      lineItems: lineItems,
      discount: discount,
      gstin: gstin,
      gstPercent: gstPercent,
      note: note,
      createdAt: posted,
      createdBy: createdBy,
      voidedAt: voidedAt,
      voidedBy: voided ? 'Owner' : null,
      voidReason: voided ? voidReason : null,
    );
    bills[id] = bill;

    // Deterministic id shared with the bill - see `FakeStore.bills`'s doc
    // comment for why - so void/lookup never needs a secondary index.
    ledgerEntries.putIfAbsent(partyId, () => <LedgerEntry>[]).add(
          LedgerEntry(
            id: id,
            partyId: partyId,
            type: LedgerEntryType.bill,
            amount: bill.total,
            direction: LedgerEntryType.bill.directionFor(partyType),
            date: posted,
            refType: 'bill',
            refId: id,
            createdAt: posted,
            voidedAt: voidedAt,
            voidedBy: bill.voidedBy,
            voidReason: bill.voidReason,
          ),
        );
    return bill;
  }

  // Two suppliers, to prove the ledger screen is party-type generic, and to
  // show the payable figure already includes a credit note (§2.5 of
  // `docs/billing-requirements.md`).
  const supplierType = LedgerPartyType.supplier;

  addBill(
    'sp_1',
    supplierType,
    daysAgo(21),
    const [BillLineItem(description: 'Cement 50kg bags', quantity: 37, rate: 500)],
    note: 'Invoice 4417',
  );
  addEntry('sp_1', LedgerEntryType.payment, 10000, daysAgo(9),
      partyType: supplierType, note: 'NEFT', paymentMode: PaymentMode.bank);

  // A real GST rate, not a reference figure: 18% on the post-discount
  // subtotal of 30,000 is 5,400, so the posted total (35,400) is visibly
  // different from the pre-tax item subtotal (31,000) on screen.
  addBill(
    'sp_2',
    supplierType,
    daysAgo(19),
    const [
      BillLineItem(description: 'TMT steel bars, 12mm', quantity: 500, rate: 62),
    ],
    discount: const Discount(type: DiscountType.flat, value: 1000),
    gstin: '07AAAAA0000A1Z5',
    gstPercent: 18,
    note: 'Invoice 982',
  );
  addEntry('sp_2', LedgerEntryType.payment, 15000, daysAgo(10),
      partyType: supplierType,
      note: 'Cash on delivery',
      paymentMode: PaymentMode.cash);
  addEntry('sp_2', LedgerEntryType.credit, 2000, daysAgo(6),
      partyType: supplierType, note: 'Return - damaged bags');

  for (final (i, name) in ['Sharma Hardware', 'Nagpal Cement Depot'].indexed) {
    final partyId = 'sp_${i + 1}';
    final list = ledgerEntries[partyId]!;
    parties.add(
      LedgerParty(
        id: partyId,
        partyType: supplierType,
        name: name,
        balance: _liveBalance(list),
        updatedAt: now,
      ),
    );
  }

  // Three customers, so the receivables dashboard and a party's Bills /
  // Payments / Ledger tabs all have something real to show - including a
  // discount, a GSTIN/tax reference, every payment mode, and a voided bill
  // so the void history is visible without posting one by hand.
  const customerType = LedgerPartyType.customer;

  // An item-level discount: this one line is reduced on its own, separately
  // from any bill-level discount (there is none here) - the "that one item,
  // reduced" case `BillLineItem.discount`'s doc comment describes.
  addBill(
    'cust_1',
    customerType,
    daysAgo(15),
    const [
      BillLineItem(
        description: 'Labour charges - October',
        quantity: 1,
        rate: 25000,
        discount: Discount(type: DiscountType.flat, value: 500),
      ),
    ],
    note: 'Site labour for the month, less an early-payment discount',
  );
  addEntry('cust_1', LedgerEntryType.payment, 15000, daysAgo(5),
      partyType: customerType,
      note: 'Part payment',
      paymentMode: PaymentMode.upi);

  // A bill-level PERCENTAGE discount (5% of the 97,000 item subtotal =
  // 4,850 off), to exercise the discount type the old flat-only field could
  // never express.
  addBill(
    'cust_2',
    customerType,
    daysAgo(26),
    const [
      BillLineItem(description: 'Modular kitchen install', quantity: 1, rate: 85000),
      BillLineItem(description: 'Hardware fittings', quantity: 1, rate: 12000),
    ],
    discount: const Discount(type: DiscountType.percent, value: 5),
    note: 'Kitchen - Phase 1',
  );
  // A bill raised twice by mistake, then voided - the void UI and history
  // have something real to show without anyone having to post one by hand.
  addBill(
    'cust_2',
    customerType,
    daysAgo(24),
    const [BillLineItem(description: 'Extra labour', quantity: 2, rate: 1500)],
    note: 'Posted in error',
    voided: true,
    voidReason: 'Duplicate of bill #2 - the labour was already billed there',
  );
  addEntry('cust_2', LedgerEntryType.payment, 50000, daysAgo(14),
      partyType: customerType,
      note: 'Advance against the kitchen job',
      paymentMode: PaymentMode.bank);

  // A second real GST rate: 18% on the post-discount subtotal of 80,000 is
  // 14,400, posting a total (94,400) that visibly includes tax rather than
  // just carrying it as an unverified reference number.
  addBill(
    'cust_3',
    customerType,
    daysAgo(12),
    const [BillLineItem(description: 'Steel almirahs, 2-door', quantity: 10, rate: 8200)],
    discount: const Discount(type: DiscountType.flat, value: 2000),
    gstin: '29AAAAA0000A1Z5',
    gstPercent: 18,
    note: 'Invoice for the office fit-out',
  );
  addEntry('cust_3', LedgerEntryType.payment, 40000, daysAgo(4),
      partyType: customerType,
      note: 'Cheque #004521',
      paymentMode: PaymentMode.cheque);

  for (final (i, name) in [
    'Rao Construction',
    'Verma Interiors',
    'Metro Traders',
  ].indexed) {
    final partyId = 'cust_${i + 1}';
    final list = ledgerEntries[partyId]!;
    parties.add(
      LedgerParty(
        id: partyId,
        partyType: customerType,
        name: name,
        balance: _liveBalance(list),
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
    bills: bills,
    billCounter: billNumber,
  );
}

/// The sum of every **non-voided** entry's signed amount - the same rule
/// `FakeStore.balanceOf` enforces at read time, applied here so a seeded
/// party's opening `balance` never disagrees with the entries it was seeded
/// with (see [LedgerParty.balance]'s doc comment).
double _liveBalance(List<LedgerEntry> entries) => entries
    .where((e) => !e.isVoided)
    .fold(0.0, (sum, e) => sum + e.signedAmount);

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
