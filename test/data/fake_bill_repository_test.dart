// Exercises `FakeBillRepository` and the `voidEntry`/`voidBill` half of
// `FakeLedgerRepository` added for customer billing - see
// `docs/billing-requirements.md`. Builds a bare, deterministic store rather
// than the full demo seed, so each test starts from a known, minimal state.

import 'package:flutter_app/src/core/discount.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/data/fakes/fake_repositories.dart';
import 'package:flutter_app/src/data/fakes/fake_store.dart';
import 'package:flutter_app/src/data/fakes/seed_data.dart';
import 'package:flutter_app/src/models/bill.dart';
import 'package:flutter_app/src/models/bill_line_item.dart';
import 'package:flutter_app/src/models/business_settings.dart';
import 'package:flutter_app/src/models/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

SeedBundle _emptySeed() => const SeedBundle(
      settings: BusinessSettings(),
      workers: [],
      wages: {},
      attendance: {},
      holidays: {},
      parties: [],
      ledgerEntries: {},
      lockedCycleKeys: {},
      bills: {},
      billCounter: 0,
    );

void main() {
  group('createBill posts exactly one LedgerEntry', () {
    test(
        'amount equals the post-discount total, linked by refType/refId, '
        'and the party balance moves by the same signed amount', () async {
      final store = FakeStore.fromSeed(_emptySeed());
      final ledger = FakeLedgerRepository(store);
      final bills = FakeBillRepository(store);

      final customerId = await ledger.addParty(
        const LedgerParty(
          id: '',
          partyType: LedgerPartyType.customer,
          name: 'Rao Construction',
        ),
      );

      final billId = await bills.createBill(
        Bill(
          id: '',
          partyId: customerId,
          billNumber: 0,
          date: DateTime(2026, 10, 7),
          lineItems: const [
            BillLineItem(description: 'Labour', quantity: 2, rate: 1500),
            BillLineItem(description: 'Materials', quantity: 1, rate: 4000),
          ],
          discount: const Discount(type: DiscountType.flat, value: 500),
        ),
      );

      final entries = await ledger.getEntries(customerId);
      expect(entries, hasLength(1),
          reason: 'posting a bill must drop exactly one LedgerEntry');

      final entry = entries.single;
      expect(entry.type, LedgerEntryType.bill);
      expect(entry.refType, 'bill');
      expect(entry.refId, billId);
      expect(entry.amount, 2 * 1500 + 4000 - 500,
          reason: 'the entry carries the post-discount total, not the '
              'subtotal');
      expect(entry.direction, LedgerDirection.debit,
          reason: 'a sales bill raises what a customer owes');

      final party = await ledger.getParty(customerId);
      expect(party!.balance, entry.signedAmount);
    });

    test('a purchase bill from a supplier posts a credit entry and lowers '
        'the business\'s payable', () async {
      final store = FakeStore.fromSeed(_emptySeed());
      final ledger = FakeLedgerRepository(store);
      final bills = FakeBillRepository(store);

      final supplierId = await ledger.addParty(
        const LedgerParty(
          id: '',
          partyType: LedgerPartyType.supplier,
          name: 'Sharma Hardware',
        ),
      );

      await bills.createBill(
        Bill(
          id: '',
          partyId: supplierId,
          billNumber: 0,
          date: DateTime(2026, 10, 7),
          lineItems: const [
            BillLineItem(description: 'Cement', quantity: 10, rate: 500),
          ],
        ),
      );

      final party = await ledger.getParty(supplierId);
      expect(party!.balance, -5000,
          reason: 'negative means the business owes the supplier');
    });
  });

  group('bill numbering does not collide under concurrent-ish calls', () {
    test('many bills posted together each get a distinct billNumber',
        () async {
      final store = FakeStore.fromSeed(_emptySeed());
      final ledger = FakeLedgerRepository(store);
      final bills = FakeBillRepository(store);

      final customerId = await ledger.addParty(
        const LedgerParty(
          id: '',
          partyType: LedgerPartyType.customer,
          name: 'Metro Traders',
        ),
      );

      Future<String> post(int n) => bills.createBill(
            Bill(
              id: '',
              partyId: customerId,
              billNumber: 0,
              date: DateTime(2026, 10, 7),
              lineItems: [
                BillLineItem(description: 'Item $n', quantity: 1, rate: 100),
              ],
            ),
          );

      // Fired without awaiting each other first - the closest a
      // single-isolate test can get to "two devices posting at once".
      final ids = await Future.wait([for (var i = 0; i < 10; i++) post(i)]);
      final posted = await bills.getBills(customerId);
      final numbers = posted.map((b) => b.billNumber).toSet();

      expect(ids.toSet(), hasLength(10), reason: 'every bill got a distinct id');
      expect(numbers, hasLength(10),
          reason: 'every bill got a distinct billNumber - no two devices '
              'claiming the same next number');
      expect(numbers, {1, 2, 3, 4, 5, 6, 7, 8, 9, 10});
    });
  });

  group('voidEntry excludes the entry from the party balance', () {
    test('voiding a posted payment reverses its effect on the balance',
        () async {
      final store = FakeStore.fromSeed(_emptySeed());
      final ledger = FakeLedgerRepository(store);

      final customerId = await ledger.addParty(
        const LedgerParty(
          id: '',
          partyType: LedgerPartyType.customer,
          name: 'Verma Interiors',
        ),
      );
      await ledger.addEntry(
        LedgerEntry(
          id: '',
          partyId: customerId,
          type: LedgerEntryType.bill,
          amount: 10000,
          direction: LedgerDirection.debit,
          date: DateTime(2026, 10, 1),
        ),
      );
      await ledger.addEntry(
        LedgerEntry(
          id: '',
          partyId: customerId,
          type: LedgerEntryType.payment,
          amount: 4000,
          direction: LedgerDirection.credit,
          date: DateTime(2026, 10, 5),
        ),
      );

      final before = await ledger.getParty(customerId);
      expect(before!.balance, 6000);

      final paymentEntry =
          (await ledger.getEntries(customerId)).firstWhere((e) => e.type == LedgerEntryType.payment);
      await ledger.voidEntry(customerId, paymentEntry.id,
          by: 'admin@example.com', reason: 'Recorded against the wrong customer');

      final after = await ledger.getParty(customerId);
      expect(after!.balance, 10000,
          reason: 'voiding the payment must remove its effect, returning '
              'the balance to what the bill alone would make it');

      final entries = await ledger.getEntries(customerId);
      final voided = entries.firstWhere((e) => e.id == paymentEntry.id);
      expect(voided.isVoided, isTrue);
      expect(voided.voidReason, 'Recorded against the wrong customer');
      expect(entries, hasLength(2),
          reason: 'voiding keeps the entry - it never deletes it');
    });
  });

  group('voidBill voids the bill and its linked entry together', () {
    test('both sides agree, and the balance effect is reversed', () async {
      final store = FakeStore.fromSeed(_emptySeed());
      final ledger = FakeLedgerRepository(store);
      final bills = FakeBillRepository(store);

      final customerId = await ledger.addParty(
        const LedgerParty(
          id: '',
          partyType: LedgerPartyType.customer,
          name: 'Metro Traders',
        ),
      );
      final billId = await bills.createBill(
        Bill(
          id: '',
          partyId: customerId,
          billNumber: 0,
          date: DateTime(2026, 10, 7),
          lineItems: const [
            BillLineItem(description: 'Steel almirah', quantity: 1, rate: 8200),
          ],
        ),
      );

      await bills.voidBill(billId,
          by: 'admin@example.com', reason: 'Duplicate of bill #1');

      final bill = await bills.getBill(billId);
      expect(bill!.isVoided, isTrue);
      expect(bill.voidReason, 'Duplicate of bill #1');

      final entries = await ledger.getEntries(customerId);
      expect(entries.single.id, billId);
      expect(entries.single.isVoided, isTrue,
          reason: 'the bill and its linked entry must never disagree on '
              'voided-ness');

      final party = await ledger.getParty(customerId);
      expect(party!.balance, 0,
          reason: 'voiding the only bill returns the account to settled');
    });

    test('voiding a bill cannot be done twice', () async {
      final store = FakeStore.fromSeed(_emptySeed());
      final ledger = FakeLedgerRepository(store);
      final bills = FakeBillRepository(store);

      final customerId = await ledger.addParty(
        const LedgerParty(
          id: '',
          partyType: LedgerPartyType.customer,
          name: 'Rao Construction',
        ),
      );
      final billId = await bills.createBill(
        Bill(
          id: '',
          partyId: customerId,
          billNumber: 0,
          date: DateTime(2026, 10, 7),
          lineItems: const [
            BillLineItem(description: 'Labour', quantity: 1, rate: 5000),
          ],
        ),
      );

      await bills.voidBill(billId, by: 'admin', reason: 'first void');
      await bills.voidBill(billId, by: 'admin', reason: 'second void');

      final bill = await bills.getBill(billId);
      expect(bill!.voidReason, 'first void',
          reason: 'voiding an already-voided bill must be a no-op, not '
              'overwrite the original reason');

      final party = await ledger.getParty(customerId);
      expect(party!.balance, 0,
          reason: 'a second void must not double-reverse the balance');
    });
  });

  group('deleteEntry refuses a bill-backed entry', () {
    test('the only correction for a posted bill is voiding it', () async {
      final store = FakeStore.fromSeed(_emptySeed());
      final ledger = FakeLedgerRepository(store);
      final bills = FakeBillRepository(store);

      final customerId = await ledger.addParty(
        const LedgerParty(
          id: '',
          partyType: LedgerPartyType.customer,
          name: 'Rao Construction',
        ),
      );
      final billId = await bills.createBill(
        Bill(
          id: '',
          partyId: customerId,
          billNumber: 0,
          date: DateTime(2026, 10, 7),
          lineItems: const [
            BillLineItem(description: 'Labour', quantity: 1, rate: 5000),
          ],
        ),
      );

      expect(
        () => ledger.deleteEntry(customerId, billId),
        throwsStateError,
      );
    });
  });

  group('an over-discounted bill is rejected, not posted inverted', () {
    // Found by the billing acceptance test suite (test/billing_acceptance_test.dart)
    // before any real bill could reach this path: Bill.total has no floor,
    // so a discount larger than the subtotal makes total negative. Posted
    // verbatim as a LedgerEntry's amount, a negative value double-negates
    // through signedAmount and inverts the ledger direction - an
    // over-discounted SALE would read as reducing what the customer owes,
    // and an over-discounted PURCHASE bill would read as reducing what the
    // business owes the supplier. Both are the opposite of what happened.
    test('a discount larger than the subtotal is refused', () async {
      final store = FakeStore.fromSeed(_emptySeed());
      final ledger = FakeLedgerRepository(store);
      final bills = FakeBillRepository(store);

      final customerId = await ledger.addParty(
        const LedgerParty(
          id: '',
          partyType: LedgerPartyType.customer,
          name: 'Rao Construction',
        ),
      );

      expect(
        () => bills.createBill(
          Bill(
            id: '',
            partyId: customerId,
            billNumber: 0,
            date: DateTime(2026, 10, 7),
            lineItems: const [
              BillLineItem(description: 'Labour', quantity: 1, rate: 100),
            ],
            discount: const Discount(type: DiscountType.flat, value: 500),
          ),
        ),
        throwsStateError,
        reason: 'subtotal 100, discount 500 -> total -400; must be refused, '
            'never posted as a negative-amount ledger entry',
      );
    });

    test('a discount exactly equal to the subtotal is allowed - a free '
        'bill, not an inverted one', () async {
      final store = FakeStore.fromSeed(_emptySeed());
      final ledger = FakeLedgerRepository(store);
      final bills = FakeBillRepository(store);

      final customerId = await ledger.addParty(
        const LedgerParty(
          id: '',
          partyType: LedgerPartyType.customer,
          name: 'Rao Construction',
        ),
      );

      final billId = await bills.createBill(
        Bill(
          id: '',
          partyId: customerId,
          billNumber: 0,
          date: DateTime(2026, 10, 7),
          lineItems: const [
            BillLineItem(description: 'Labour', quantity: 1, rate: 100),
          ],
          discount: const Discount(type: DiscountType.flat, value: 100),
        ),
      );

      final entries = await ledger.getEntries(customerId);
      expect(entries.single.amount, 0,
          reason: 'total == 0 is a legitimate free bill, not an error - '
              'only a NEGATIVE total must be refused');
      expect(billId, isNotEmpty);
    });
  });
}
