import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/models/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

/// The ledger has exactly one sign convention:
///
///   **a positive balance means the party owes the business.**
///
/// Everything here asserts that one sentence, because it is the rule the
/// whole ledger engine rests on and it is shared by worker advances and
/// supplier accounts. It previously disagreed with itself - `payment` and
/// `credit` carried a single fixed direction that was correct for one party
/// type and backwards for the other.
void main() {
  LedgerEntry entryOf(
    LedgerEntryType type,
    double amount,
    LedgerPartyType party,
  ) =>
      LedgerEntry(
        id: 'e',
        partyId: 'p',
        type: type,
        amount: amount,
        direction: type.directionFor(party),
        date: DateTime(2026, 10, 7),
      );

  double balanceOf(List<LedgerEntry> entries) =>
      entries.fold(0.0, (sum, e) => sum + e.signedAmount);

  group('worker account', () {
    const worker = LedgerPartyType.worker;

    test('an advance makes the worker owe the business', () {
      final b = balanceOf([entryOf(LedgerEntryType.advance, 2000, worker)]);
      expect(b, 2000);
      expect(b, greaterThan(0), reason: 'positive means they owe us');
    });

    test('a fine and a deduction also increase what they owe', () {
      expect(
        balanceOf([
          entryOf(LedgerEntryType.advance, 2000, worker),
          entryOf(LedgerEntryType.fine, 200, worker),
          entryOf(LedgerEntryType.deduction, 450, worker),
        ]),
        2650,
      );
    });

    test('paying the worker settles what they owe, back to zero', () {
      expect(
        balanceOf([
          entryOf(LedgerEntryType.advance, 2000, worker),
          entryOf(LedgerEntryType.fine, 200, worker),
          entryOf(LedgerEntryType.payment, 2200, worker),
        ]),
        0,
      );
    });

    test('overpaying a worker leaves the business owing them', () {
      final b = balanceOf([
        entryOf(LedgerEntryType.advance, 1000, worker),
        entryOf(LedgerEntryType.payment, 1500, worker),
      ]);
      expect(b, -500);
      expect(b, lessThan(0), reason: 'negative means we owe them');
    });
  });

  group('supplier account', () {
    const supplier = LedgerPartyType.supplier;

    test('an unpaid bill means the business owes the supplier', () {
      final b = balanceOf([entryOf(LedgerEntryType.bill, 50000, supplier)]);
      expect(b, -50000);
      expect(b, lessThan(0), reason: 'negative means we owe them');
    });

    test('paying a supplier reduces what the business owes', () {
      expect(
        balanceOf([
          entryOf(LedgerEntryType.bill, 50000, supplier),
          entryOf(LedgerEntryType.payment, 30000, supplier),
        ]),
        -20000,
      );
    });

    test('a credit note reduces what the business owes', () {
      expect(
        balanceOf([
          entryOf(LedgerEntryType.bill, 50000, supplier),
          entryOf(LedgerEntryType.payment, 30000, supplier),
          entryOf(LedgerEntryType.credit, 5000, supplier),
        ]),
        -15000,
      );
    });

    test('settling a bill in full returns the account to zero', () {
      expect(
        balanceOf([
          entryOf(LedgerEntryType.bill, 18500, supplier),
          entryOf(LedgerEntryType.payment, 18500, supplier),
        ]),
        0,
      );
    });
  });

  group('the direction of a payment depends on the party', () {
    test('paying a worker and paying a supplier move opposite ways', () {
      final toWorker =
          LedgerEntryType.payment.directionFor(LedgerPartyType.worker);
      final toSupplier =
          LedgerEntryType.payment.directionFor(LedgerPartyType.supplier);

      expect(toWorker, LedgerDirection.credit);
      expect(toSupplier, LedgerDirection.debit);
      expect(
        toWorker,
        isNot(toSupplier),
        reason: 'this is why direction cannot be a property of the type alone',
      );
    });

    test('every other type keeps one direction for both parties', () {
      for (final type in LedgerEntryType.values) {
        if (type == LedgerEntryType.payment) continue;
        expect(
          type.directionFor(LedgerPartyType.worker),
          type.directionFor(LedgerPartyType.supplier),
          reason: '${type.code} should not depend on the party',
        );
      }
    });
  });

  group('entry types offered per party', () {
    test('a worker account never offers supplier-only entry types', () {
      final worker = LedgerEntryType.forParty(LedgerPartyType.worker);
      expect(worker, isNot(contains(LedgerEntryType.bill)));
      expect(worker, isNot(contains(LedgerEntryType.credit)));
    });

    test('a supplier account never offers wage-only entry types', () {
      final supplier = LedgerEntryType.forParty(LedgerPartyType.supplier);
      expect(supplier, isNot(contains(LedgerEntryType.advance)));
      expect(supplier, isNot(contains(LedgerEntryType.fine)));
      expect(supplier, isNot(contains(LedgerEntryType.deduction)));
    });
  });
}
