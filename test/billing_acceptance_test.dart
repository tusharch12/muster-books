import 'package:flutter_app/src/core/discount.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/core/roles.dart';
import 'package:flutter_app/src/models/bill.dart';
import 'package:flutter_app/src/models/bill_line_item.dart';
import 'package:flutter_app/src/models/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins every testable acceptance criterion in
/// `docs/billing-requirements.md` §5, against the model/domain contract that
/// has already landed (`Bill`, `BillLineItem`, the void fields on
/// `LedgerEntry`, `LedgerPartyType.customer`, `PaymentMode`, `Role`). No
/// repository exists yet, so criteria that are really about repository/UI
/// behaviour are pinned at the one layer that already exists: the
/// permission check (`Role.canVoidLedgerEntries` etc.) or the value a
/// correct repository implementation MUST use (`Bill.total`). Each group
/// below is labelled with the acceptance-criterion number it covers.
///
/// **UPDATED, not left pinning a superseded formula.** §2.2/§2.3 of
/// `docs/billing-requirements.md` - flat-only discount, GST as pure
/// reference - were reopened and superseded on 2026-10-10: discounts are
/// now flat-or-percent at both the item and bill level, and GST is a real
/// calculation (`Bill.gstPercent` in, `Bill.taxAmount` derived and folded
/// into `Bill.total`). Every assertion below that depended on the old
/// "subtotal minus flat discount, tax never added" rule has been rewritten
/// against the new one - see `Bill`'s class doc comment for the exact
/// locked order this file now exercises instead.
void main() {
  Bill billOf({
    required List<BillLineItem> lineItems,
    Discount? discount,
    String? gstin,
    double? gstPercent,
  }) =>
      Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 1,
        date: DateTime(2026, 10, 10),
        lineItems: lineItems,
        discount: discount,
        gstin: gstin,
        gstPercent: gstPercent,
      );

  LedgerEntry entryOf(
    LedgerEntryType type,
    double amount,
    LedgerPartyType party, {
    DateTime? voidedAt,
    String? voidedBy,
    String? voidReason,
  }) =>
      LedgerEntry(
        id: 'e',
        partyId: 'p',
        type: type,
        amount: amount,
        direction: type.directionFor(party),
        date: DateTime(2026, 10, 10),
        voidedAt: voidedAt,
        voidedBy: voidedBy,
        voidReason: voidReason,
      );

  double balanceOf(Iterable<LedgerEntry> entries) =>
      entries.fold(0.0, (sum, e) => sum + e.signedAmount);

  /// The balance a correct implementation must report: the sum of
  /// [LedgerEntry.signedAmount] over entries that are **not** voided. See
  /// [LedgerEntry.isVoided]'s doc comment - this is the exclusion every
  /// caller of this data must apply, because `signedAmount` itself does not
  /// know about voiding.
  double correctBalanceOf(Iterable<LedgerEntry> entries) =>
      balanceOf(entries.where((e) => !e.isVoided));

  // --------------------------------------------------------------------
  // §5.1 - subtotal with no discount
  // --------------------------------------------------------------------
  group('criterion 1 - a bill with three line items and no discount', () {
    test('totals to the exact sum of its line amounts', () {
      final bill = billOf(lineItems: const [
        BillLineItem(description: 'Cement 20kg', quantity: 10, rate: 350),
        BillLineItem(description: 'Labour', quantity: 2, rate: 500),
        BillLineItem(description: 'Transport', quantity: 1, rate: 250),
      ]);

      // 10*350 + 2*500 + 1*250 = 3500 + 1000 + 250 = 4750
      expect(bill.itemSubtotal, 4750);
      expect(
        bill.total,
        4750,
        reason: 'no discount and no GST means total must equal itemSubtotal '
            'exactly - a rounding or sign slip here overcharges or '
            'undercharges every bill with no discount at all',
      );
    });
  });

  // --------------------------------------------------------------------
  // §5.2 - discount reduces total, never the figure the ledger would post
  // (updated: discount is now a Discount(type, value) pair, not a bare
  // double, and is applied to itemSubtotal rather than a single "subtotal")
  // --------------------------------------------------------------------
  group('criterion 2 - a bill with a discount', () {
    test('total is the post-discount figure, not the itemSubtotal', () {
      final bill = billOf(
        lineItems: const [
          BillLineItem(description: 'Paint', quantity: 4, rate: 1200),
        ],
        discount: const Discount(type: DiscountType.flat, value: 800),
      );

      expect(bill.itemSubtotal, 4800);
      expect(bill.total, 4000,
          reason: 'itemSubtotal (4800) - flat discount (800)');
      expect(
        bill.total,
        isNot(bill.itemSubtotal),
        reason: 'a repository that posts itemSubtotal instead of total '
            'would overcharge the customer by exactly the discount amount',
      );
    });

    test(
        'the value a correct repository must carry into the posted '
        'LedgerEntry.amount is bill.total, not bill.itemSubtotal - pinned '
        'at the model level per Bill\'s own doc comment, since there is no '
        'repository yet to post through', () {
      final bill = billOf(
        lineItems: const [
          BillLineItem(description: 'Tiles', quantity: 100, rate: 60),
        ],
        discount: const Discount(type: DiscountType.flat, value: 500),
      );
      expect(bill.itemSubtotal, 6000);
      expect(bill.total, 5500);

      // Simulate what a correct BillRepository.create must do: post one
      // LedgerEntry whose amount is bill.total.
      final correctlyPostedEntry = LedgerEntry(
        id: 'e1',
        partyId: bill.partyId!,
        type: LedgerEntryType.bill,
        amount: bill.total,
        direction:
            LedgerEntryType.bill.directionFor(LedgerPartyType.customer),
        date: bill.date,
        refType: 'bill',
        refId: bill.id,
      );

      expect(correctlyPostedEntry.amount, 5500);
      expect(
        correctlyPostedEntry.amount,
        isNot(bill.itemSubtotal),
        reason: 'if a repository implementation posts bill.itemSubtotal '
            'here instead of bill.total, every discounted bill overcharges '
            'the customer by exactly the discount - this is the single '
            'most important value this test suite pins for the repository '
            'author',
      );
      expect(correctlyPostedEntry.signedAmount, 5500);
    });

    test('a percentage discount is computed against itemSubtotal, not '
        'grossSubtotal - new in this pass, since §2.2 originally ruled '
        'percentage out entirely', () {
      final bill = billOf(
        lineItems: const [
          BillLineItem(description: 'Paint', quantity: 4, rate: 1200),
        ],
        discount: const Discount(type: DiscountType.percent, value: 10),
      );

      expect(bill.itemSubtotal, 4800);
      expect(bill.total, 4320, reason: '4800 - 10% of 4800');
    });
  });

  // --------------------------------------------------------------------
  // §5.3 / §5.4 - direction of a bill depends on who is being billed
  // --------------------------------------------------------------------
  group('criterion 3 - a sales bill posted to a customer', () {
    test('increases their balance by exactly the bill total', () {
      final bill = billOf(
        lineItems: const [
          BillLineItem(description: 'Service', quantity: 1, rate: 12000),
        ],
        discount: const Discount(type: DiscountType.flat, value: 1000),
      );
      expect(bill.total, 11000);

      final balance = balanceOf([
        entryOf(LedgerEntryType.bill, bill.total, LedgerPartyType.customer),
      ]);

      expect(balance, 11000);
      expect(balance, bill.total,
          reason: 'the customer must owe exactly the bill total, no more '
              'and no less');
      expect(balance, greaterThan(0),
          reason: 'positive means the customer owes the business');
    });
  });

  group('criterion 4 - a purchase bill recorded from a supplier', () {
    test('increases what the business owes them by exactly the bill total',
        () {
      final bill = billOf(lineItems: const [
        BillLineItem(description: 'Steel rods', quantity: 50, rate: 900),
      ]);
      expect(bill.total, 45000);

      final balance = balanceOf([
        entryOf(LedgerEntryType.bill, bill.total, LedgerPartyType.supplier),
      ]);

      expect(balance, -45000);
      expect(balance, -bill.total);
      expect(balance, lessThan(0),
          reason: 'negative means the business owes the supplier');
    });
  });

  // --------------------------------------------------------------------
  // §5.5 - a payment reduces each account correctly
  // --------------------------------------------------------------------
  group('criterion 5 - a payment', () {
    test('recorded against a customer reduces their balance', () {
      final balance = balanceOf([
        entryOf(LedgerEntryType.bill, 10000, LedgerPartyType.customer),
        entryOf(LedgerEntryType.payment, 4000, LedgerPartyType.customer),
      ]);
      expect(balance, 6000,
          reason: 'a customer receipt must reduce what they owe, never '
              'increase it');
    });

    test('recorded against a supplier reduces the business\'s payable', () {
      final balance = balanceOf([
        entryOf(LedgerEntryType.bill, 10000, LedgerPartyType.supplier),
        entryOf(LedgerEntryType.payment, 4000, LedgerPartyType.supplier),
      ]);
      expect(balance, -6000,
          reason: 'paying a supplier must shrink the negative payable '
              'balance toward zero');
    });
  });

  // --------------------------------------------------------------------
  // §5.6 - a credit note reduces the business's payable
  // --------------------------------------------------------------------
  group('criterion 6 - a credit note posted to a supplier', () {
    test('reduces the business\'s payable by the credit amount', () {
      final balance = balanceOf([
        entryOf(LedgerEntryType.bill, 20000, LedgerPartyType.supplier),
        entryOf(LedgerEntryType.credit, 3000, LedgerPartyType.supplier),
      ]);
      expect(balance, -17000,
          reason: 'a credit note from a supplier must behave exactly like '
              'a partial payment on the payable figure - -20000 + 3000');
    });
  });

  // --------------------------------------------------------------------
  // §5.7 - the full signed balance includes credit notes, never a naive
  // "billed minus paid" shortcut
  // --------------------------------------------------------------------
  group('criterion 7 - the running balance after bill, payment and credit '
      'note', () {
    test('accounts for all three entries, not just bill and payment', () {
      final entries = [
        entryOf(LedgerEntryType.bill, 50000, LedgerPartyType.supplier),
        entryOf(LedgerEntryType.payment, 20000, LedgerPartyType.supplier),
        entryOf(LedgerEntryType.credit, 5000, LedgerPartyType.supplier),
      ];

      final fullBalance = balanceOf(entries);
      expect(fullBalance, -25000,
          reason: '-50000 (bill) + 20000 (payment) + 5000 (credit note)');

      final naiveBilledMinusPaid =
          balanceOf(entries.where((e) => e.type != LedgerEntryType.credit));
      expect(
        naiveBilledMinusPaid,
        isNot(fullBalance),
        reason: 'a dashboard figure computed as "billed minus paid" alone, '
            'ignoring credit notes, understates how much has actually been '
            'settled - it would show -30000 still owed when only -25000 is '
            'really owed, overstating the payable by exactly the credit '
            'note amount',
      );
      expect(naiveBilledMinusPaid, -30000);
    });
  });

  // --------------------------------------------------------------------
  // §5.8 - isVoided must be checked by the caller; signedAmount itself
  // does not know about voiding
  // --------------------------------------------------------------------
  group('criterion 8 - a voided entry must not count toward the balance',
      () {
    test(
        'summing signedAmount over non-voided entries only gives a '
        'different (correct) answer than summing over every entry when '
        'one is voided', () {
      final entries = [
        entryOf(LedgerEntryType.bill, 50000, LedgerPartyType.supplier),
        entryOf(
          LedgerEntryType.payment,
          20000,
          LedgerPartyType.supplier,
          voidedAt: DateTime(2026, 10, 11),
          voidedBy: 'owner',
          voidReason: 'wrong supplier selected by mistake',
        ),
      ];

      final ifVoidIsIgnored = balanceOf(entries);
      final correctBalance = correctBalanceOf(entries);

      expect(
        ifVoidIsIgnored,
        isNot(correctBalance),
        reason: 'a repository that sums signedAmount without first '
            'filtering on isVoided will silently include a voided payment '
            'in the payable figure - this is exactly the "hard part" '
            'flagged for whoever builds the repository',
      );
      expect(ifVoidIsIgnored, -30000,
          reason: 'wrong: this treats the voided 20000 payment as if it '
              'still happened');
      expect(correctBalance, -50000,
          reason: 'right: the voided payment contributes nothing, so the '
              'full 50000 bill is still outstanding');

      final votedEntry = entries[1];
      expect(votedEntry.isVoided, isTrue);
      expect(
        votedEntry.signedAmount,
        20000,
        reason: 'signedAmount itself does not know about voiding by design '
            '- see LedgerEntry.signedAmount\'s doc comment - so a caller '
            'that forgets to check isVoided fails loudly with a visibly '
            'wrong balance instead of this getter quietly returning zero',
      );
      expect(votedEntry.voidReason, 'wrong supplier selected by mistake');
      expect(votedEntry.voidedBy, 'owner');
    });
  });

  // --------------------------------------------------------------------
  // §5.9 / §5.10 / §5.11 - the role capability split
  // --------------------------------------------------------------------
  group('criterion 9 - who may post a bill or a payment', () {
    test('a normal user can create bills, same as an admin', () {
      expect(Role.user.canCreateBills, isTrue,
          reason: 'the owner\'s confirmed decision: billing posts '
              'immediately for any signed-in user, not admin-only');
      expect(Role.admin.canCreateBills, isTrue);
    });
  });

  group('criterion 10 - who may void a posted bill or payment', () {
    test('a normal user cannot void anything; only an admin can', () {
      expect(
        Role.user.canVoidLedgerEntries,
        isFalse,
        reason: 'this is the permission check a repository implementation '
            'must enforce. We cannot call the (not-yet-built) repository '
            'to see that it returns a permission error rather than a '
            'silent no-op, but we can and must pin that the capability '
            'itself is false for a normal user - a repository that does '
            'not consult this getter cannot possibly satisfy criterion 10',
      );
      expect(Role.admin.canVoidLedgerEntries, isTrue);
    });
  });

  group('criterion 11 - the worker ledger stays admin-only, unaffected by '
      'billing', () {
    test('a normal user still cannot record a worker advance/fine/'
        'deduction', () {
      expect(
        Role.user.canRecordLedgerEntries,
        isFalse,
        reason: 'canCreateBills widening to true for a normal user must '
              'not have widened this getter too - worker advances/fines/'
              'deductions are a separate capability by design',
      );
      expect(Role.admin.canRecordLedgerEntries, isTrue);
    });
  });

  // --------------------------------------------------------------------
  // §5.12 / §5.13 - UPDATED: these pinned "GST never feeds total" under the
  // old reference-only rule. That rule is superseded - GST is now a real
  // calculation (gstin stays pure reference; gstPercent/taxAmount do not).
  // --------------------------------------------------------------------
  group('criterion 12 - a blank GSTIN/gstPercent never blocks posting', () {
    test('a bill with null gstin and null gstPercent constructs fine, '
        'taxAmount reads zero, and total is unaffected', () {
      final bill = billOf(
        lineItems: const [
          BillLineItem(description: 'Repair', quantity: 1, rate: 2500),
        ],
        gstin: null,
        gstPercent: null,
      );

      expect(bill.gstin, isNull);
      expect(bill.gstPercent, isNull);
      expect(bill.taxAmount, 0);
      expect(bill.total, 2500,
          reason: 'GST fields being absent must never block construction, '
              'and a null gstPercent must read as zero tax, not an error');
    });
  });

  group('criterion 13 (superseded) - gstin stays independent of total; '
      'gstPercent now deliberately is NOT, and taxAmount folds into total',
      () {
    test('two bills identical except for gstin have identical totals - '
        'gstin is still pure reference', () {
      final lineItems = const [
        BillLineItem(description: 'AMC - October', quantity: 1, rate: 8000),
      ];

      final withoutGstin = billOf(lineItems: lineItems, gstin: null);
      final withGstin =
          billOf(lineItems: lineItems, gstin: '27AAAAA0000A1Z5');

      expect(withoutGstin.total, withGstin.total,
          reason: 'changing gstin must never change total - it carries no '
              'arithmetic, unlike gstPercent now');
      expect(withGstin.total, 8000);
    });

    test('changing gstPercent DOES change total now - this is the whole '
        'point of the change from a reference figure to a real '
        'calculation', () {
      final lineItems = const [
        BillLineItem(description: 'Consulting', quantity: 10, rate: 1000),
      ];

      final withoutTax = billOf(lineItems: lineItems, gstPercent: null);
      final withTax = billOf(lineItems: lineItems, gstPercent: 18);

      expect(withoutTax.total, 10000);
      expect(withTax.taxAmount, 1800, reason: '18% of itemSubtotal (10000)');
      expect(withTax.total, 11800,
          reason: 'taxAmount is now ADDED into total, per the owner\'s '
              'explicit instruction superseding the old reference-only '
              'rule - this is the single most important behavioural '
              'change this test suite pins for this pass');
      expect(
        withTax.total,
        isNot(withoutTax.total),
        reason: 'under the superseded rule these would have been equal; '
            'under the new rule they must not be',
      );
    });
  });

  // --------------------------------------------------------------------
  // Degenerate / unspecified inputs - gaps the requirements doc's prose
  // does not pin down. These tests PIN today's actual behaviour (so a
  // silent future change is caught) and flag it as a question for the
  // repository layer rather than asserting it is correct.
  // --------------------------------------------------------------------
  group('degenerate inputs the spec does not pin down', () {
    test(
        'GAP: a bill with zero line items has a total of zero and nothing '
        'in the model rejects it', () {
      final bill = billOf(lineItems: const []);
      expect(bill.itemSubtotal, 0);
      expect(bill.total, 0);
      // Bill's own doc comment calls this "a UI/repository validation
      // question, not a model invariant" - confirmed here. A repository
      // that happily posts a zero-item, zero-amount bill will create a
      // LedgerEntry with amount 0, which is harmless to the balance but
      // pollutes the bill history with a meaningless record. Flagging for
      // the repository author to decide whether to reject this upstream.
    });

    test(
        'GAP: a discount larger than itemSubtotal drives '
        'subtotalAfterDiscount (and total) negative, unclamped - the model '
        'does not stop this', () {
      final bill = billOf(
        lineItems: const [
          BillLineItem(description: 'Small item', quantity: 1, rate: 100),
        ],
        discount: const Discount(type: DiscountType.flat, value: 500),
      );
      expect(bill.itemSubtotal, 100);
      expect(
        bill.subtotalAfterDiscount,
        -400,
        reason: 'nothing in Bill.subtotalAfterDiscount clamps at zero - an '
            'over-sized discount silently produces a negative figure, and '
            'this is now the precise figure the repository guard should '
            'check (see Bill\'s class doc comment)',
      );
      expect(bill.total, -400,
          reason: 'with no gstPercent, total mirrors subtotalAfterDiscount '
              'exactly, so the same bug is still visible at total too');
      // REAL CONSEQUENCE: LedgerEntry.amount is conventionally treated as
      // a non-negative magnitude, with sign carried entirely by
      // LedgerDirection (see signedAmount: debit => +amount, credit =>
      // -amount). If a repository naively posts amount: bill.total here
      // with direction bill.directionFor(customer) == debit, the entry's
      // signedAmount comes out NEGATIVE despite being a "bill" - i.e. an
      // over-discounted sales invoice would silently *reduce* what the
      // customer owes instead of charging them a smaller amount, or
      // (worse) partly cancel out an unrelated earlier balance. This is a
      // genuine design gap: the model does not say whether a repository
      // must (a) reject discount > itemSubtotal, (b) clamp total at zero,
      // or (c) flip direction when total is negative. None of those is
      // implemented or specified. Flagging for product/dev decision
      // before a repository ships this path. The existing guard
      // (`created.total < 0`) still works against the new formula
      // unchanged, but checking `created.subtotalAfterDiscount < 0`
      // instead (or additionally) would let the error message name the
      // discount as the cause even when gstPercent is set and could
      // otherwise obscure a negative subtotalAfterDiscount by coincidence
      // (it can't make it positive - tax keeps the same sign - but a
      // repository author reading only `total` would have to re-derive
      // that reasoning instead of reading it off a field built for it).
      final entryIfPostedNaively = LedgerEntry(
        id: 'e',
        partyId: bill.partyId!,
        type: LedgerEntryType.bill,
        amount: bill.total,
        direction:
            LedgerEntryType.bill.directionFor(LedgerPartyType.customer),
        date: bill.date,
      );
      expect(
        entryIfPostedNaively.signedAmount,
        -400,
        reason: 'a "sales bill" that decreases the customer\'s balance is '
            'backwards - this is the concrete failure mode of shipping an '
            'unclamped over-discount straight into the ledger',
      );
    });

    test(
        'GAP: a negative quantity on a line item silently produces a '
        'negative line amount and a negative subtotal', () {
      final bill = billOf(lineItems: const [
        BillLineItem(description: 'Return of stock', quantity: -5, rate: 100),
      ]);
      expect(bill.itemSubtotal, -500);
      expect(bill.total, -500);
      // No validation anywhere rejects a negative quantity. This might be
      // an intentional way to model a return/adjustment line, or it might
      // be an unvalidated typo waiting to undercharge a customer by twice
      // the line amount (once as a wrong positive line elsewhere, once as
      // this silently-negative one). The requirements doc never mentions
      // returns or negative lines, so this is genuinely ambiguous -
      // flagging rather than assuming either reading.
    });

    test(
        'GAP: a negative rate behaves the same as a negative quantity - '
        'the model does not distinguish "the owner meant a discount" from '
        '"the owner mistyped a minus sign"', () {
      final bill = billOf(lineItems: const [
        BillLineItem(description: 'Mistyped rate', quantity: 3, rate: -50),
      ]);
      expect(bill.itemSubtotal, -150);
    });

    test(
        'GAP: LedgerEntry.amount accepts a negative value and signedAmount '
        'applies the direction\'s sign on top of it, double-negating - '
        'amount is implicitly assumed to be a non-negative magnitude but '
        'nothing enforces that', () {
      final entry = LedgerEntry(
        id: 'e',
        partyId: 'p',
        type: LedgerEntryType.bill,
        amount: -1000,
        direction: LedgerEntryType.bill.directionFor(LedgerPartyType.supplier),
        date: DateTime(2026, 10, 10),
      );
      // directionFor(bill, supplier) == credit => signedAmount = -amount.
      // With a negative amount that becomes +1000, i.e. a "bill received"
      // entry that INCREASES a negative payable back toward zero - the
      // exact opposite of what a bill is supposed to do. This is only
      // reachable if some caller passes a negative amount in (e.g. by
      // naively forwarding an unclamped Bill.total, as above), but the
      // model itself does nothing to prevent it.
      expect(entry.signedAmount, 1000);
    });
  });

  // --------------------------------------------------------------------
  // Sanity: forParty/directionFor contract for the new customer party
  // type, already covered in test/ledger_sign_test.dart but re-asserted
  // here against Bill-shaped amounts rather than bare numbers, as a
  // belt-and-braces cross-check specific to this acceptance suite.
  // --------------------------------------------------------------------
  group('cross-check against the Bill model\'s own total', () {
    test('a bill\'s total, not its itemSubtotal, is what must flow into '
        'every ledger-sign assertion above', () {
      final bill = billOf(
        lineItems: const [
          BillLineItem(description: 'A', quantity: 2, rate: 100),
          BillLineItem(description: 'B', quantity: 1, rate: 50),
        ],
        discount: const Discount(type: DiscountType.flat, value: 30),
      );
      expect(bill.itemSubtotal, 250);
      expect(bill.total, 220);

      final customerBalance = balanceOf([
        entryOf(LedgerEntryType.bill, bill.total, LedgerPartyType.customer),
      ]);
      expect(customerBalance, 220);
      expect(
        customerBalance,
        isNot(bill.itemSubtotal),
        reason: 'if this ever equals 250, someone wired the itemSubtotal '
            'into the ledger instead of the total',
      );
    });
  });
}
