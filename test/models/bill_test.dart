import 'package:flutter_app/src/core/discount.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/models/bill.dart';
import 'package:flutter_app/src/models/bill_line_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BillLineItem.grossAmount', () {
    test('is quantity times rate, derived not stored', () {
      const line = BillLineItem(description: 'Cement', quantity: 20, rate: 450);
      expect(line.grossAmount, 9000);
    });

    test('netAmount equals grossAmount when there is no line discount', () {
      const line = BillLineItem(description: 'Cement', quantity: 20, rate: 450);
      expect(line.netAmount, line.grossAmount);
    });

    test('a flat line discount reduces netAmount but not grossAmount', () {
      const line = BillLineItem(
        description: 'Cement',
        quantity: 20,
        rate: 450,
        discount: Discount(type: DiscountType.flat, value: 400),
      );
      expect(line.grossAmount, 9000);
      expect(line.netAmount, 8600);
    });

    test('a percentage line discount is computed against grossAmount', () {
      const line = BillLineItem(
        description: 'Cement',
        quantity: 20,
        rate: 450,
        discount: Discount(type: DiscountType.percent, value: 10),
      );
      expect(line.grossAmount, 9000);
      expect(line.netAmount, 8100, reason: '9000 - 10% of 9000');
    });

    test('round-trips through toMap/fromMap, including a line discount', () {
      const line = BillLineItem(
        description: '20kg cement bags',
        quantity: 20,
        rate: 450,
        discount: Discount(type: DiscountType.percent, value: 5),
      );
      final restored = BillLineItem.fromMap(line.toMap());

      expect(restored.description, line.description);
      expect(restored.quantity, line.quantity);
      expect(restored.rate, line.rate);
      expect(restored.grossAmount, line.grossAmount);
      expect(restored.discount, line.discount);
      expect(restored.netAmount, line.netAmount);
    });

    test('round-trips with no discount at all', () {
      const line = BillLineItem(description: 'Labour', quantity: 2, rate: 600);
      final restored = BillLineItem.fromMap(line.toMap());
      expect(restored.discount, isNull);
    });
  });

  group('Discount.amountOff', () {
    test('flat ignores the gross figure it is handed', () {
      const discount = Discount(type: DiscountType.flat, value: 300);
      expect(discount.amountOff(1000), 300);
      expect(discount.amountOff(50), 300,
          reason: 'flat is unclamped at this level - see Discount.value\'s '
              'doc comment');
    });

    test('percent scales with the gross figure it is handed', () {
      const discount = Discount(type: DiscountType.percent, value: 20);
      expect(discount.amountOff(1000), 200);
      expect(discount.amountOff(500), 100);
    });
  });

  group('Bill - the three subtotal stages, with no bill-level discount or '
      'tax', () {
    Bill billOf(List<BillLineItem> lines, {Discount? discount}) => Bill(
          id: 'b1',
          partyId: 'p1',
          billNumber: 1,
          date: DateTime(2026, 10, 7),
          lineItems: lines,
          discount: discount,
        );

    test('grossSubtotal is the sum of every line\'s grossAmount', () {
      final bill = billOf(const [
        BillLineItem(description: 'Cement', quantity: 20, rate: 450),
        BillLineItem(description: 'Labour', quantity: 2, rate: 600),
      ]);

      expect(bill.grossSubtotal, 9000 + 1200);
    });

    test('itemSubtotal equals grossSubtotal when no line has its own '
        'discount', () {
      final bill = billOf(const [
        BillLineItem(description: 'Cement', quantity: 20, rate: 450),
      ]);

      expect(bill.itemSubtotal, bill.grossSubtotal);
      expect(bill.itemSubtotal, 9000);
    });

    test('itemSubtotal reflects each line\'s own discount, summed', () {
      final bill = billOf(const [
        BillLineItem(
          description: 'Cement',
          quantity: 20,
          rate: 450,
          discount: Discount(type: DiscountType.flat, value: 400),
        ),
        BillLineItem(description: 'Labour', quantity: 2, rate: 600),
      ]);

      // (9000 - 400) + 1200 = 8600 + 1200 = 9800
      expect(bill.grossSubtotal, 10200);
      expect(bill.itemSubtotal, 9800);
    });

    test('subtotalAfterDiscount equals itemSubtotal with no bill-level '
        'discount, and total equals subtotalAfterDiscount with no GST',
        () {
      final bill = billOf(const [
        BillLineItem(description: 'Cement', quantity: 20, rate: 450),
      ]);
      expect(bill.subtotalAfterDiscount, bill.itemSubtotal);
      expect(bill.total, bill.subtotalAfterDiscount);
      expect(bill.total, 9000);
    });

    test('a bill-level discount is taken off itemSubtotal, never off '
        'grossSubtotal', () {
      final bill = billOf(
        const [
          BillLineItem(
            description: 'Cement',
            quantity: 20,
            rate: 450,
            discount: Discount(type: DiscountType.flat, value: 400),
          ),
        ],
        discount: const Discount(type: DiscountType.flat, value: 300),
      );

      expect(bill.grossSubtotal, 9000);
      expect(bill.itemSubtotal, 8600, reason: '9000 - 400 (line discount)');
      expect(bill.subtotalAfterDiscount, 8300,
          reason: '8600 - 300 (bill discount), NOT 9000 - 400 - 300');
      expect(bill.total, 8300);
    });

    test('an empty line list is a zero-amount bill at every stage', () {
      final bill = billOf(const []);
      expect(bill.grossSubtotal, 0);
      expect(bill.itemSubtotal, 0);
      expect(bill.subtotalAfterDiscount, 0);
      expect(bill.total, 0);
    });
  });

  group('Bill - GST is a real calculation now', () {
    test('taxAmount is zero and total is unaffected when gstPercent is null',
        () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 1,
        date: DateTime(2026, 10, 7),
        lineItems: const [
          BillLineItem(description: 'Cement', quantity: 20, rate: 450),
        ],
      );
      expect(bill.taxAmount, 0);
      expect(bill.total, bill.subtotalAfterDiscount);
    });

    test('taxAmount is derived from subtotalAfterDiscount, not from '
        'itemSubtotal or grossSubtotal', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 1,
        date: DateTime(2026, 10, 7),
        lineItems: const [
          BillLineItem(description: 'Service', quantity: 1, rate: 1000),
        ],
        discount: const Discount(type: DiscountType.flat, value: 200),
        gstPercent: 18,
      );

      expect(bill.itemSubtotal, 1000);
      expect(bill.subtotalAfterDiscount, 800);
      expect(bill.taxAmount, 144, reason: '18% of 800, not of 1000');
      expect(bill.total, 944);
    });

    test('changing gstin never changes taxAmount or total - gstin stays '
        'pure reference', () {
      final withoutGstin = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 1,
        date: DateTime(2026, 10, 7),
        lineItems: const [
          BillLineItem(description: 'AMC', quantity: 1, rate: 8000),
        ],
        gstPercent: 18,
      );
      final withGstin = withoutGstin.copyWith(gstin: '27AAAAA0000A1Z5');

      expect(withGstin.taxAmount, withoutGstin.taxAmount);
      expect(withGstin.total, withoutGstin.total);
    });
  });

  group('Bill - the full worked example: item discount + bill discount + '
      'GST, every intermediate value pinned', () {
    test('computes in the exact locked order, not some other equally '
        'plausible one', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 1,
        date: DateTime(2026, 10, 10),
        lineItems: const [
          // lineGross = 20 * 450 = 9000
          // line discount: flat 400 off  => lineNet = 8600
          BillLineItem(
            description: 'Cement 20 bags',
            quantity: 20,
            rate: 450,
            discount: Discount(type: DiscountType.flat, value: 400),
          ),
          // lineGross = 2 * 600 = 1200
          // line discount: 10% off => lineNet = 1080
          BillLineItem(
            description: 'Labour',
            quantity: 2,
            rate: 600,
            discount: Discount(type: DiscountType.percent, value: 10),
          ),
          // lineGross = lineNet = 250 (no line discount)
          BillLineItem(description: 'Transport', quantity: 1, rate: 250),
        ],
        // bill-level discount: 5% off itemSubtotal
        discount: const Discount(type: DiscountType.percent, value: 5),
        gstPercent: 18,
        gstin: '27AAAAA0000A1Z5',
      );

      // --- line level ---
      expect(bill.lineItems[0].grossAmount, 9000);
      expect(bill.lineItems[0].netAmount, 8600);
      expect(bill.lineItems[1].grossAmount, 1200);
      expect(bill.lineItems[1].netAmount, 1080, reason: '1200 - 10% of 1200');
      expect(bill.lineItems[2].grossAmount, 250);
      expect(bill.lineItems[2].netAmount, 250);

      // --- bill level, one stage at a time ---
      // grossSubtotal = 9000 + 1200 + 250 = 10450 (not used by discount math,
      // pinned here only to prove it is NOT what the bill discount reads).
      expect(bill.grossSubtotal, 10450);

      // itemSubtotal = 8600 + 1080 + 250 = 9930
      expect(bill.itemSubtotal, 9930);

      // subtotalAfterDiscount = 9930 - 5% of 9930 = 9930 - 496.5 = 9433.5
      expect(bill.subtotalAfterDiscount, closeTo(9433.5, 1e-9));

      // taxAmount = 18% of 9433.5 = 1698.03
      expect(bill.taxAmount, closeTo(1698.03, 1e-9));

      // total = 9433.5 + 1698.03 = 11131.53
      expect(bill.total, closeTo(11131.53, 1e-9));

      // The alternative (wrong) orderings this test exists to rule out:
      // discounting grossSubtotal directly would have given a different
      // subtotalAfterDiscount...
      final wrongIfDiscountedGrossSubtotal =
          bill.grossSubtotal - bill.grossSubtotal * 0.05;
      expect(bill.subtotalAfterDiscount,
          isNot(closeTo(wrongIfDiscountedGrossSubtotal, 1e-9)));
      // ...and taxing itemSubtotal instead of subtotalAfterDiscount would
      // have given a different taxAmount.
      final wrongIfTaxedItemSubtotal = bill.itemSubtotal * 0.18;
      expect(bill.taxAmount, isNot(closeTo(wrongIfTaxedItemSubtotal, 1e-9)));

      // gstin remains pure reference - present, but no part of any figure
      // above.
      expect(bill.gstin, '27AAAAA0000A1Z5');
    });
  });

  group('Bill void state', () {
    test('isVoided is false until voidedAt is set', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 1,
        date: DateTime(2026, 10, 7),
        lineItems: const [],
      );
      expect(bill.isVoided, isFalse);

      final voided = bill.copyWith(
        voidedAt: DateTime(2026, 10, 8),
        voidedBy: 'admin@example.com',
        voidReason: 'duplicate entry',
      );
      expect(voided.isVoided, isTrue);
      expect(voided.voidReason, 'duplicate entry');
    });
  });

  group('Bill round-trips through toMap/fromMap, including line items, '
      'discounts at both levels, and gstPercent', () {
    test('every field survives the trip', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 337,
        date: DateTime(2026, 10, 7),
        lineItems: const [
          BillLineItem(
            description: 'Cement',
            quantity: 20,
            rate: 450,
            discount: Discount(type: DiscountType.flat, value: 200),
          ),
          BillLineItem(description: 'Labour', quantity: 2, rate: 600),
        ],
        discount: const Discount(type: DiscountType.percent, value: 10),
        gstin: '27AAAAA0000A1Z5',
        gstPercent: 18,
        note: 'Bn Sharma Ji',
        createdAt: DateTime(2026, 10, 7, 10, 30),
        createdBy: 'owner@example.com',
      );

      final restored = Bill.fromMap(bill.id, bill.toMap());

      expect(restored.partyId, bill.partyId);
      expect(restored.billNumber, bill.billNumber);
      expect(restored.date, bill.date);
      expect(restored.lineItems.length, 2);
      expect(restored.lineItems[0].discount, bill.lineItems[0].discount);
      expect(restored.grossSubtotal, bill.grossSubtotal);
      expect(restored.itemSubtotal, bill.itemSubtotal);
      expect(restored.discount, bill.discount);
      expect(restored.subtotalAfterDiscount, bill.subtotalAfterDiscount);
      expect(restored.gstin, bill.gstin);
      expect(restored.gstPercent, bill.gstPercent);
      expect(restored.taxAmount, bill.taxAmount);
      expect(restored.total, bill.total);
      expect(restored.note, bill.note);
      expect(restored.createdBy, bill.createdBy);
      expect(restored.isVoided, isFalse);
    });

    test('a bill with no discount at either level and no gstPercent '
        'round-trips with null discount fields, not zero-value ones', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 1,
        date: DateTime(2026, 10, 7),
        lineItems: const [
          BillLineItem(description: 'Cement', quantity: 20, rate: 450),
        ],
      );
      final restored = Bill.fromMap(bill.id, bill.toMap());
      expect(restored.discount, isNull);
      expect(restored.lineItems.single.discount, isNull);
      expect(restored.gstPercent, isNull);
    });
  });

  group('Bill.externalReference', () {
    test('round-trips through toMap/fromMap for a purchase bill', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'supplier-1',
        billNumber: 42,
        date: DateTime(2026, 10, 7),
        lineItems: const [
          BillLineItem(description: 'Cement', quantity: 20, rate: 450),
        ],
        externalReference: 'INV-4521',
      );

      final restored = Bill.fromMap(bill.id, bill.toMap());

      expect(restored.externalReference, 'INV-4521');
      expect(restored.billNumber, bill.billNumber,
          reason: 'externalReference is a sibling of billNumber, not a '
              'replacement for it');
    });

    test('is null by default, as for every sales bill', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'customer-1',
        billNumber: 1,
        date: DateTime(2026, 10, 7),
        lineItems: const [],
      );
      final restored = Bill.fromMap(bill.id, bill.toMap());
      expect(restored.externalReference, isNull);
    });

    test('copyWith sets externalReference without disturbing billNumber',
        () {
      final bill = Bill(
        id: 'b1',
        partyId: 'supplier-1',
        billNumber: 42,
        date: DateTime(2026, 10, 7),
        lineItems: const [],
      );
      final updated = bill.copyWith(externalReference: 'INV-4521');

      expect(updated.externalReference, 'INV-4521');
      expect(updated.billNumber, 42);
    });
  });
}
