import 'package:flutter_app/src/core/attendance_cycle.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/data/fakes/seed_data.dart';
import 'package:flutter_app/src/models/attendance_entry.dart';
import 'package:flutter_app/src/models/business_settings.dart';
import 'package:flutter_app/src/models/ledger.dart';
import 'package:flutter_app/src/models/payroll_result.dart';
import 'package:flutter_app/src/models/wage.dart';
import 'package:flutter_app/src/models/worker.dart';
import 'package:flutter_app/src/providers/real_payroll_source.dart';
import 'package:flutter_app/src/repositories/repositories.dart';
import 'package:flutter_test/flutter_test.dart';

/// Independent second pass over the `directionFor` sign fix.
///
/// `test/ledger_sign_test.dart` was written by the same agent that wrote the
/// fix, so it pins the convention from the inside. This file attacks the
/// places that test does not reach: data that predates the fix, enum growth,
/// repeated and zero-amount entries, accumulated rounding, the seeded demo
/// data, and the one consumer that reads entry *types* while ignoring entry
/// *direction*.
///
/// The convention under test, stated once: **a positive balance means the
/// party owes the business.**

LedgerEntry _entry(
  LedgerEntryType type,
  double amount,
  LedgerPartyType party, {
  String id = 'e',
  DateTime? date,
}) =>
    LedgerEntry(
      id: id,
      partyId: 'p',
      type: type,
      amount: amount,
      direction: type.directionFor(party),
      date: date ?? DateTime(2026, 10, 7),
    );

double _balanceOf(List<LedgerEntry> entries) =>
    entries.fold(0.0, (sum, e) => sum + e.signedAmount);

/// What the pre-fix code stored: one fixed `defaultDirection` per type.
/// `advance`/`fine`/`deduction`/`payment` were all `debit`; `bill` and
/// `credit` were both `credit`. Reproduced here as the raw Firestore map so
/// the test exercises the real read path, [LedgerEntry.fromMap].
const _legacyDefaultDirection = <LedgerEntryType, String>{
  LedgerEntryType.advance: 'debit',
  LedgerEntryType.fine: 'debit',
  LedgerEntryType.deduction: 'debit',
  LedgerEntryType.payment: 'debit',
  LedgerEntryType.bill: 'credit',
  LedgerEntryType.credit: 'credit',
};

LedgerEntry _legacyRow(LedgerEntryType type, double amount, {String id = 'L'}) =>
    LedgerEntry.fromMap(id, {
      'partyId': 'p',
      'type': type.code,
      'amount': amount,
      'direction': _legacyDefaultDirection[type],
      'date': DateTime(2026, 9, 1),
    });

void main() {
  // --------------------------------------------------------------------------
  // Gap 1: the fix changed how new entries are signed. It did not, and cannot,
  // change rows already written. Nothing re-derives direction on read.
  // --------------------------------------------------------------------------
  group('rows written before the fix still carry the old sign', () {
    test('direction is read back from storage, never re-derived from the type',
        () {
      final row = _legacyRow(LedgerEntryType.payment, 3000);

      expect(
        row.direction,
        LedgerDirection.debit,
        reason: 'LedgerEntry.fromMap trusts the stored direction string. '
            'There is no code path anywhere that compares it against '
            'type.directionFor(partyType), so a wrong-signed row is '
            'indistinguishable from a right-signed one.',
      );
      expect(
        row.direction,
        isNot(LedgerEntryType.payment.directionFor(LedgerPartyType.worker)),
        reason: 'the fix says a worker payment is a credit; this stored row '
            'says debit, and the row wins',
      );
    });

    test('a worker who repaid an advance before the fix is shown owing double',
        () {
      // The real history: 5000 advance taken, 3000 repaid in cash.
      // Truth is a 2000 balance. Both rows were written pre-fix.
      final legacy = [
        _legacyRow(LedgerEntryType.advance, 5000, id: 'L1'),
        _legacyRow(LedgerEntryType.payment, 3000, id: 'L2'),
      ];
      final sameHistoryToday = [
        _entry(LedgerEntryType.advance, 5000, LedgerPartyType.worker, id: 'e1'),
        _entry(LedgerEntryType.payment, 3000, LedgerPartyType.worker, id: 'e2'),
      ];

      expect(_balanceOf(sameHistoryToday), 2000,
          reason: 'the convention, applied to the same two events today');
      expect(
        _balanceOf(legacy),
        8000,
        reason: 'MONEY: the stored rows read back as 8000, not 2000. The '
            'worker is shown owing Rs 6000 they do not owe - twice the '
            'repayment - and the next payslip will try to recover it. Nothing '
            'in lib/ migrates these rows, and '
            'FirebaseLedgerRepository.recomputeBalance (the designated repair '
            'tool) re-sums the same stored directions, so it cannot fix them '
            'either. A migration that rewrites direction from '
            'type.directionFor(party) is still owed.',
      );
    });

    test('a supplier credit note written before the fix moves the wrong way',
        () {
      final legacy = [
        _legacyRow(LedgerEntryType.bill, 50000, id: 'L1'),
        _legacyRow(LedgerEntryType.credit, 5000, id: 'L2'),
      ];
      final sameHistoryToday = [
        _entry(LedgerEntryType.bill, 50000, LedgerPartyType.supplier, id: 'e1'),
        _entry(LedgerEntryType.credit, 5000, LedgerPartyType.supplier,
            id: 'e2'),
      ];

      expect(_balanceOf(sameHistoryToday), -45000,
          reason: 'a credit note reduces what the business owes');
      expect(
        _balanceOf(legacy),
        -55000,
        reason: 'MONEY: the business is shown owing Rs 10000 more than it '
            'does - twice the credit note - so it pays a supplier for goods '
            'that were already credited back.',
      );
    });

    test('a supplier payment written before the fix was already correct', () {
      // The old fixed direction for `payment` was debit, which is what a
      // supplier payment still is. Only the worker side and `credit` moved,
      // which bounds how much historical data needs repairing.
      expect(
        _legacyRow(LedgerEntryType.payment, 1).direction,
        LedgerEntryType.payment.directionFor(LedgerPartyType.supplier),
      );
      expect(
        _legacyRow(LedgerEntryType.bill, 1).direction,
        LedgerEntryType.bill.directionFor(LedgerPartyType.supplier),
      );
      expect(
        _legacyRow(LedgerEntryType.advance, 1).direction,
        LedgerEntryType.advance.directionFor(LedgerPartyType.worker),
      );
    });
  });

  // --------------------------------------------------------------------------
  // Gap 2: directionFor switches exhaustively on the entry type, so adding an
  // entry type is a compile error. It does NOT switch exhaustively on the
  // party type - it tests `party == worker` and lets everything else fall into
  // the supplier branch, silently.
  // --------------------------------------------------------------------------
  group('a party type the enum does not have yet', () {
    test('TRIPWIRE RESOLVED: customer is here, and directionFor is now an '
        'exhaustive switch over party too, not an if/else', () {
      expect(
        LedgerPartyType.values,
        hasLength(3),
        reason: 'This count used to be the tripwire for a payment-only '
            'if/else (`party == worker ? credit : debit`) that would have '
            'silently signed a new party type like a supplier. That if/else '
            'is gone - directionFor (lib/src/core/enums.dart) is now a switch '
            'on `this` whose every arm itself switches on `party` with no '
            'default, for every one of the six entry types, not just '
            'payment. So adding LedgerPartyType.customer did not compile '
            'until bill, payment AND credit were each told explicitly what '
            'a customer account does - see directionFor\'s doc comment and '
            'test/ledger_sign_test.dart\'s "three-way divergence on payment" '
            'and "sign convention for a bill is party-dependent" groups for '
            'what was decided. If you are here because you added a FOURTH '
            'party type: the switch will already have forced you to decide '
            'every arm before this test file even ran, so update this count '
            'to match and extend the two test files above rather than '
            'treating a passing compile as proof the direction is right.',
      );
    });

    test('every entry type decides its direction for every known party type',
        () {
      for (final type in LedgerEntryType.values) {
        for (final party in LedgerPartyType.values) {
          expect(
            type.directionFor(party),
            isA<LedgerDirection>(),
            reason: '${type.code} must have an answer for ${party.code}',
          );
        }
      }
    });
  });

  // --------------------------------------------------------------------------
  // Gap 3: the existing tests use one entry per type. Real accounts repeat.
  // --------------------------------------------------------------------------
  group('accounts with many entries', () {
    test('repeated entries of one type each move the balance once', () {
      const worker = LedgerPartyType.worker;
      final b = _balanceOf([
        _entry(LedgerEntryType.advance, 2000, worker, id: 'a1'),
        _entry(LedgerEntryType.advance, 1500, worker, id: 'a2'),
        _entry(LedgerEntryType.advance, 500, worker, id: 'a3'),
        _entry(LedgerEntryType.payment, 1000, worker, id: 'p1'),
        _entry(LedgerEntryType.payment, 1000, worker, id: 'p2'),
      ]);

      expect(b, 2000,
          reason: '2000+1500+500 taken, 2000 repaid, so 2000 still owed');
    });

    test('a worker account carrying every entry type at once still sums once',
        () {
      const worker = LedgerPartyType.worker;
      // `forParty` keeps bill and credit out of the worker entry sheet, but
      // nothing in LedgerParty or LedgerEntry enforces that, and a payroll
      // job or an import could write either. Assert the sum stays coherent
      // rather than pretend it cannot happen.
      final b = _balanceOf([
        _entry(LedgerEntryType.advance, 5000, worker, id: '1'),
        _entry(LedgerEntryType.fine, 200, worker, id: '2'),
        _entry(LedgerEntryType.deduction, 450, worker, id: '3'),
        _entry(LedgerEntryType.payment, 1000, worker, id: '4'),
        _entry(LedgerEntryType.bill, 300, worker, id: '5'),
        _entry(LedgerEntryType.credit, 100, worker, id: '6'),
      ]);

      // +5000 +200 +450 -1000 -300 +100
      expect(b, 4450,
          reason: 'every type is debit for a worker except payment and bill');
      expect(
        LedgerEntryType.forParty(worker),
        isNot(contains(LedgerEntryType.bill)),
        reason: 'the only thing keeping a bill off a worker account is the UI '
            'entry list - the model accepts it',
      );
    });

    test('a supplier account carrying every entry type at once sums once', () {
      const supplier = LedgerPartyType.supplier;
      final b = _balanceOf([
        _entry(LedgerEntryType.bill, 50000, supplier, id: '1'),
        _entry(LedgerEntryType.bill, 18500, supplier, id: '2'),
        _entry(LedgerEntryType.payment, 30000, supplier, id: '3'),
        _entry(LedgerEntryType.credit, 5000, supplier, id: '4'),
        _entry(LedgerEntryType.advance, 2000, supplier, id: '5'),
        _entry(LedgerEntryType.fine, 500, supplier, id: '6'),
        _entry(LedgerEntryType.deduction, 1000, supplier, id: '7'),
      ]);

      // -50000 -18500 +30000 +5000 +2000 +500 +1000
      expect(b, -30000,
          reason: 'bill is the only credit on the supplier side');
    });

    test('the order entries are summed in does not change the balance', () {
      const worker = LedgerPartyType.worker;
      final entries = [
        _entry(LedgerEntryType.advance, 5000, worker, id: '1'),
        _entry(LedgerEntryType.payment, 1200, worker, id: '2'),
        _entry(LedgerEntryType.fine, 300, worker, id: '3'),
        _entry(LedgerEntryType.payment, 800, worker, id: '4'),
      ];

      expect(
        _balanceOf(entries.reversed.toList()),
        _balanceOf(entries),
        reason: 'the statement screen sorts by date and the party balance is a '
            'running increment; the two must not be able to disagree',
      );
    });
  });

  // --------------------------------------------------------------------------
  // Gap 4: zero and degenerate amounts.
  // --------------------------------------------------------------------------
  group('zero and degenerate amounts', () {
    test('a zero-amount entry leaves the balance and its sign untouched', () {
      const worker = LedgerPartyType.worker;
      final withZero = _balanceOf([
        _entry(LedgerEntryType.advance, 2000, worker, id: '1'),
        _entry(LedgerEntryType.payment, 0, worker, id: '2'),
      ]);

      expect(withZero, 2000);
      expect(withZero > 0, isTrue,
          reason: 'a Rs 0 entry must not change who owes whom');
    });

    test('a zero-amount credit does not make an empty account read negative',
        () {
      // A credit of zero has signedAmount -0.0. Dart's -0.0 == 0.0 and
      // -0.0 > 0 is false, so the "we owe them" colour and the
      // `balance.abs() < 0.5` settled test both behave. Pinned because a
      // future `balance.isNegative` check would not.
      final b = _balanceOf([_entry(LedgerEntryType.payment, 0, LedgerPartyType.worker)]);

      expect(b, 0);
      expect(b > 0, isFalse);
      expect(b < 0, isFalse,
          reason: 'an account with one zero-amount credit is settled, not '
              'owed - note b.isNegative is true here, so never branch on that');
    });

    test('an account with no entries at all is settled, not owing', () {
      expect(_balanceOf(const []), 0);
    });
  });

  // --------------------------------------------------------------------------
  // Gap 5: accumulated rounding. The screens treat anything under half a
  // rupee as settled, which is what makes this safe. That tolerance is the
  // invariant, not the exact sum.
  // --------------------------------------------------------------------------
  group('rounding over many small entries', () {
    test('an advance repaid in seven equal instalments reads as settled', () {
      const worker = LedgerPartyType.worker;
      final instalment = 5000.0 / 7;
      final b = _balanceOf([
        _entry(LedgerEntryType.advance, 5000, worker, id: 'a'),
        for (var i = 0; i < 7; i++)
          _entry(LedgerEntryType.payment, instalment, worker, id: 'p$i'),
      ]);

      expect(b, isNot(0),
          reason: 'binary floating point does not land on zero here - it '
              'lands on about -2.3e-13');
      expect(
        b.abs(),
        lessThan(0.5),
        reason: 'INVARIANT: LedgerVocabulary.balanceLabel and both account '
            'screens test `balance.abs() < 0.5`, which absorbs the drift and '
            'is why the owner sees "Account settled". Replacing that with '
            '`balance == 0` would show a fully repaid worker as owing a '
            'fraction of a paisa forever.',
      );
    });

    test('a hundred small fines accumulate drift but stay inside a paisa', () {
      const worker = LedgerPartyType.worker;
      final b = _balanceOf([
        for (var i = 0; i < 100; i++)
          _entry(LedgerEntryType.fine, 0.01, worker, id: 'f$i'),
      ]);

      expect(b, closeTo(1.0, 0.01),
          reason: 'a hundred one-paisa fines is one rupee, to the paisa');
    });
  });

  // --------------------------------------------------------------------------
  // Gap 6: does the demo data on screen agree with the convention?
  // --------------------------------------------------------------------------
  group('the seeded demo data', () {
    final seed = buildSeed(today: DateTime(2026, 10, 7));

    test(
        'every seeded balance equals the signed sum of that party\'s '
        'non-voided entries',
        () {
      for (final party in seed.parties) {
        final entries = seed.ledgerEntries[party.id] ?? const <LedgerEntry>[];
        expect(
          party.balance,
          _balanceOf(entries.where((e) => !e.isVoided).toList()),
          reason: 'LedgerParty.balance is a cache. ${party.id} would show a '
              'figure its own statement does not add up to, and the demo is '
              'what people judge the numbers by. A voided entry (the seed '
              'now carries one, on cust_2, to exercise the void UI) must be '
              'excluded the same way `FakeStore.balanceOf` excludes it at '
              'read time - see `LedgerParty.balance`\'s doc comment.',
        );
      }
    });

    test('every seeded entry is signed the way directionFor says it should be',
        () {
      final partyTypes = {
        for (final p in seed.parties) p.id: p.partyType,
      };
      for (final e in seed.ledgerEntries.entries) {
        final party = partyTypes[e.key];
        expect(party, isNotNull, reason: 'orphan entries for ${e.key}');
        for (final entry in e.value) {
          expect(
            entry.direction,
            entry.type.directionFor(party!),
            reason: 'seeded ${entry.type.code} on ${e.key} was written with '
                'the wrong direction, so the demo would teach the owner a '
                'sign convention the app does not use',
          );
        }
      }
    });

    test('the demo worker who part-repaid an advance still owes the remainder',
        () {
      final party = seed.parties.firstWhere((p) => p.id == 'lp_w01');

      // Seeded: 5000 advance, then a 3000 part payment in cash.
      expect(party.balance, 2000,
          reason: 'positive means the worker owes the business; "Taken from '
              'you Rs 2000" is what the screen must read');
    });

    test('the demo supplier with a part-paid bill shows the business owing',
        () {
      final party = seed.parties.firstWhere((p) => p.id == 'sp_1');

      // Seeded: 18500 bill, then a 10000 NEFT payment.
      expect(party.balance, -8500,
          reason: 'negative means the business owes the supplier; "You owe '
              'this supplier Rs 8500"');
    });

    test('a seeded party with no entries reads as settled, not as a blank', () {
      final empty = seed.parties
          .where((p) => (seed.ledgerEntries[p.id] ?? const []).isEmpty);

      expect(empty, isNotEmpty, reason: 'most demo workers have no advances');
      for (final p in empty) {
        expect(p.balance, 0);
      }
    });
  });

  // --------------------------------------------------------------------------
  // Gap 7: the one consumer that reads entry types and ignores direction.
  //
  // DELIBERATELY FAILING. This is a bug marker for a defect found while
  // auditing the sign fix, not a test to be relaxed. See the reason strings.
  // --------------------------------------------------------------------------
  group('payroll settlement against the ledger', () {
    final cycle = CycleResolver().cycleFor(DateTime(2026, 10, 15));
    final joined = DateTime(2024, 1, 1);
    final worker = Worker(
      id: 'w1',
      name: 'Ramesh',
      wageType: WageType.monthly,
      joiningDate: joined,
    );

    Future<(PayrollResult, double)> run(List<LedgerEntry> ledger) async {
      final attendance = [
        for (final d in cycle.days)
          AttendanceEntry(
            workerId: worker.id,
            date: d,
            cycleKey: cycle.key,
            status: AttendanceStatus.present,
            markedBy: 'owner',
            markedAt: d,
          ),
      ];
      final source = RealPayrollSource(
        workerRepo: _StubWorkerRepository([
          Wage(
            id: 'wage1',
            wageType: WageType.monthly,
            amount: 31000,
            effectiveFrom: joined,
          ),
        ]),
        attendanceRepo: _StubAttendanceRepository(attendance),
        holidayRepo: _StubHolidayRepository(),
        ledgerRepo: _StubLedgerRepository(
          const LedgerParty(
            id: 'lp_w1',
            partyType: LedgerPartyType.worker,
            name: 'Ramesh',
            linkedWorkerId: 'w1',
          ),
          ledger,
        ),
        settingsRepo: _StubSettingsRepository(const BusinessSettings()),
      );
      final result = await source.compute(worker: worker, cycle: cycle);
      return (result, _balanceOf(ledger));
    }

    test('an advance alone is recovered once, and the ledger agrees', () async {
      final (result, balance) = await run([
        _entry(LedgerEntryType.advance, 5000, LedgerPartyType.worker,
            id: 'a1', date: DateTime(2026, 10, 5)),
      ]);

      expect(result.basePay, 31000);
      expect(result.advances, 5000);
      expect(result.netPay, 26000);
      expect(balance, 5000,
          reason: 'baseline: with no repayment the two views agree');
    });

    test(
        'BUG: a repayment made inside the cycle is recovered from wages a '
        'second time', () async {
      // Oct 5: the worker takes a Rs 5000 advance.
      // Oct 20: the worker hands back Rs 3000 in cash. The entry sheet offers
      //         `payment` for exactly this and backdates up to three years,
      //         so this is an ordinary thing for an owner to record.
      final (result, balance) = await run([
        _entry(LedgerEntryType.advance, 5000, LedgerPartyType.worker,
            id: 'a1', date: DateTime(2026, 10, 5)),
        _entry(LedgerEntryType.payment, 3000, LedgerPartyType.worker,
            id: 'p1', date: DateTime(2026, 10, 20)),
      ]);

      expect(balance, 2000,
          reason: 'the ledger, correctly, says Rs 2000 is still outstanding');

      expect(
        result.advances,
        2000,
        reason: 'BUG in lib/src/providers/real_payroll_source.dart, '
            '_ledgerTotals (the switch on e.type): it adds `e.amount` for '
            'every `advance` and ignores `payment` entirely, so direction is '
            'never consulted. It reports Rs 5000 of advance to recover when '
            'the ledger says Rs 2000. MONEY: this worker is docked Rs 5000 '
            'from wages on top of the Rs 3000 they already handed over - '
            'Rs 3000 underpaid, and the ledger still shows Rs 2000 '
            'outstanding afterwards, so the same Rs 3000 can be recovered a '
            'third time next cycle. The in-cycle recovery figure should be '
            'the signed sum of the worker-side entries in the cycle, not a '
            'sum of amounts selected by type.',
      );
      expect(
        result.netPay,
        29000,
        reason: 'BUG: 31000 earned, Rs 2000 genuinely owed, so Rs 29000 is '
            'the correct net. The app pays Rs 26000.',
      );
    });
  });
}

// ---------------------------------------------------------------------------
// Minimal repository stubs.
//
// Deliberately NOT the fakes in lib/src/data/fakes: fake_repositories.dart
// does not currently compile against the new SessionRepository contract, and a
// ledger test has no business being blocked by an auth refactor. Each stub
// answers only the methods RealPayrollSource actually calls; noSuchMethod
// makes any other call an immediate, obvious failure.
// ---------------------------------------------------------------------------

class _StubWorkerRepository implements WorkerRepository {
  _StubWorkerRepository(this._wages);

  final List<Wage> _wages;

  @override
  Future<List<Wage>> getWages(String workerId) async => _wages;

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _StubAttendanceRepository implements AttendanceRepository {
  _StubAttendanceRepository(this._entries);

  final List<AttendanceEntry> _entries;

  @override
  Future<List<AttendanceEntry>> getWorkerCycle(
    String workerId,
    String cycleKey,
  ) async =>
      _entries
          .where((e) => e.workerId == workerId && e.cycleKey == cycleKey)
          .toList();

  @override
  Future<List<AttendanceEntry>> getDay(DateTime date) async {
    final key = dateKeyOf(date);
    return _entries.where((e) => dateKeyOf(e.date) == key).toList();
  }

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _StubHolidayRepository implements HolidayRepository {
  @override
  Future<List<Holiday>> getHolidays({
    required DateTime from,
    required DateTime to,
  }) async =>
      const [];

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _StubSettingsRepository implements SettingsRepository {
  _StubSettingsRepository(this._settings);

  final BusinessSettings _settings;

  @override
  Future<BusinessSettings> getSettings() async => _settings;

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _StubLedgerRepository implements LedgerRepository {
  _StubLedgerRepository(this._party, this._entries);

  final LedgerParty _party;
  final List<LedgerEntry> _entries;

  @override
  Stream<List<LedgerParty>> watchParties(LedgerPartyType type) =>
      Stream.value(_party.partyType == type ? [_party] : const []);

  @override
  Future<List<LedgerEntry>> getEntries(
    String partyId, {
    DateTime? from,
    DateTime? to,
  }) async =>
      partyId != _party.id
          ? const []
          : _entries.where((e) {
              if (from != null && e.date.isBefore(dateOnly(from))) return false;
              if (to != null && e.date.isAfter(dateOnly(to))) return false;
              return true;
            }).toList();

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
