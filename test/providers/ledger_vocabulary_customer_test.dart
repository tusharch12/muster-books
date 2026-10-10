// Pins `LedgerVocabulary`'s new `LedgerPartyType.customer` arms, added
// alongside customer billing. These three party types used to be two, and
// `dart analyze` caught every switch that didn't yet know what `customer`
// meant (see `docs/billing-requirements.md`) - this file is the behavioural
// half of that fix: not just "it compiles", but "it says the right words".

import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/providers/ledger_providers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const customer = LedgerVocabulary(LedgerPartyType.customer);
  const supplier = LedgerVocabulary(LedgerPartyType.supplier);
  const worker = LedgerVocabulary(LedgerPartyType.worker);

  group('the dashboard hero figure', () {
    test('is "Total receivable" for a customer, "Total payable" for a '
        'supplier - the two words the approved dashboard design uses', () {
      expect(customer.totalLabel, 'Total receivable');
      expect(supplier.totalLabel, 'Total payable');
    });
  });

  group('billLabel', () {
    test('a customer gets "Sales bill", a supplier gets "Bill received" - '
        'same underlying LedgerEntryType.bill, different direction, '
        'different sentence', () {
      expect(customer.billLabel, 'Sales bill');
      expect(supplier.billLabel, 'Bill received');
    });
  });

  group('balanceLabel', () {
    test('a positive customer balance reads "Owes you"', () {
      expect(customer.balanceLabel(5000), 'Owes you');
    });

    test('a negative customer balance (overpaid) reads "Paid in advance"', () {
      expect(customer.balanceLabel(-2000), 'Paid in advance');
    });

    test('a near-zero balance reads "Account settled", same as every other '
        'party type', () {
      expect(customer.balanceLabel(0.1), 'Account settled');
    });
  });

  group('party-noun wording', () {
    test('customer gets its own noun, not a reused worker/supplier word', () {
      expect(customer.partyNoun, 'customer');
      expect(customer.partyNounCapital, 'Customer');
      expect(customer.partyNoun, isNot(worker.partyNoun));
      expect(customer.partyNoun, isNot(supplier.partyNoun));
    });

    test('list and accounts titles name customers explicitly', () {
      expect(customer.listTitle, 'Customer accounts');
      expect(customer.accountsTitle, 'Customer accounts');
    });

    test('empty states are written for a customer, not borrowed from a '
        'supplier', () {
      expect(customer.emptyTitle, 'No customers yet');
      expect(customer.emptyMessage, contains('customer'));
    });
  });

  group('paymentsSectionLabel', () {
    test('a customer\'s tab reads "Payments"; a supplier\'s reads '
        '"Deposits"', () {
      expect(customer.paymentsSectionLabel, 'Payments');
      expect(supplier.paymentsSectionLabel, 'Deposits');
    });
  });

  group('debit/credit effect wording agrees with directionFor', () {
    test('a customer debit increases what they owe, same sentence as a '
        'worker\'s, because both conventions move the same way', () {
      expect(customer.debitLabel, worker.debitLabel);
      expect(customer.creditLabel, worker.creditLabel);
    });
  });

  group('entryTypes', () {
    test('a customer is offered exactly bill, payment, credit - same as a '
        'supplier, by construction of LedgerEntryType.forParty', () {
      expect(customer.entryTypes, [
        LedgerEntryType.bill,
        LedgerEntryType.payment,
        LedgerEntryType.credit,
      ]);
    });
  });

  group('every exhaustive switch in LedgerVocabulary has a customer arm', () {
    test('calling every getter on a customer instance does not throw', () {
      expect(customer.partyNoun, isNotEmpty);
      expect(customer.partyNounCapital, isNotEmpty);
      expect(customer.listTitle, isNotEmpty);
      expect(customer.accountsTitle, isNotEmpty);
      expect(customer.emptyTitle, isNotEmpty);
      expect(customer.emptyMessage, isNotEmpty);
      expect(customer.entriesEmptyMessage, isNotEmpty);
      expect(customer.totalLabel, isNotEmpty);
      expect(customer.addEntryTitle, isNotEmpty);
      expect(customer.debitLabel, isNotEmpty);
      expect(customer.creditLabel, isNotEmpty);
      expect(customer.billLabel, isNotEmpty);
      expect(customer.paymentsSectionLabel, isNotEmpty);
      expect(customer.balanceLabel(0), isNotEmpty);
    });
  });
}
