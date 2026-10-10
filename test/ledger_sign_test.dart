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

    test('a customer account offers the same entry types as a supplier, by '
        'name - the direction is what differs', () {
      final customer = LedgerEntryType.forParty(LedgerPartyType.customer);
      expect(customer, [
        LedgerEntryType.bill,
        LedgerEntryType.payment,
        LedgerEntryType.credit,
      ]);
      expect(customer, isNot(contains(LedgerEntryType.advance)));
      expect(customer, isNot(contains(LedgerEntryType.fine)));
      expect(customer, isNot(contains(LedgerEntryType.deduction)));
    });
  });

  group('customer account', () {
    const customer = LedgerPartyType.customer;

    test('a sales invoice makes the customer owe the business', () {
      final b = balanceOf([entryOf(LedgerEntryType.bill, 10620, customer)]);
      expect(b, 10620);
      expect(b, greaterThan(0), reason: 'positive means they owe us');
    });

    test('a receipt reduces what the customer owes', () {
      expect(
        balanceOf([
          entryOf(LedgerEntryType.bill, 10620, customer),
          entryOf(LedgerEntryType.payment, 5000, customer),
        ]),
        5620,
      );
    });

    test('a credit note issued to the customer reduces what they owe', () {
      expect(
        balanceOf([
          entryOf(LedgerEntryType.bill, 10620, customer),
          entryOf(LedgerEntryType.payment, 5000, customer),
          entryOf(LedgerEntryType.credit, 1180, customer),
        ]),
        4440,
      );
    });

    test('a deposit with no invoice yet leaves the business owing the '
        'customer', () {
      final b = balanceOf([entryOf(LedgerEntryType.payment, 5000, customer)]);
      expect(b, -5000, reason: 'negative means we owe them');
    });
  });

  group('the sign convention for a bill is party-dependent, not fixed', () {
    test('a sales invoice to a customer and a bill from a supplier move '
        'opposite ways for the same rupee amount', () {
      final toCustomer =
          LedgerEntryType.bill.directionFor(LedgerPartyType.customer);
      final fromSupplier =
          LedgerEntryType.bill.directionFor(LedgerPartyType.supplier);

      expect(toCustomer, LedgerDirection.debit);
      expect(fromSupplier, LedgerDirection.credit);
      expect(toCustomer, isNot(fromSupplier));

      expect(
        balanceOf([entryOf(LedgerEntryType.bill, 10620, LedgerPartyType.customer)]),
        10620,
      );
      expect(
        balanceOf([entryOf(LedgerEntryType.bill, 10620, LedgerPartyType.supplier)]),
        -10620,
      );
    });

    test('a credit note is the mirror of bill for the same reason', () {
      expect(
        LedgerEntryType.credit.directionFor(LedgerPartyType.customer),
        LedgerDirection.credit,
      );
      expect(
        LedgerEntryType.credit.directionFor(LedgerPartyType.supplier),
        LedgerDirection.debit,
      );
    });
  });

  group('the three-way divergence on payment', () {
    test('worker, supplier and customer payment are not all the same '
        'direction, and worker/customer agree while supplier disagrees', () {
      final toWorker =
          LedgerEntryType.payment.directionFor(LedgerPartyType.worker);
      final toSupplier =
          LedgerEntryType.payment.directionFor(LedgerPartyType.supplier);
      final toCustomer =
          LedgerEntryType.payment.directionFor(LedgerPartyType.customer);

      expect(toWorker, LedgerDirection.credit);
      expect(toSupplier, LedgerDirection.debit);
      expect(toCustomer, LedgerDirection.credit);

      expect(
        toCustomer,
        toWorker,
        reason: 'a customer paying us and a worker repaying us are both '
            'money coming in, so both are credit',
      );
      expect(
        toCustomer,
        isNot(toSupplier),
        reason: 'paying a supplier is money going out, the opposite of a '
            'customer receipt - this is the exact three-way divergence '
            'defaultDirection could never have expressed as one fixed value',
      );
    });
  });

  group('every (entryType, partyType) pair has an answer', () {
    test('directionFor is total over the full cross product', () {
      for (final type in LedgerEntryType.values) {
        for (final party in LedgerPartyType.values) {
          expect(type.directionFor(party), isA<LedgerDirection>());
        }
      }
    });
  });
}
