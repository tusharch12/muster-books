import 'package:flutter_app/src/core/discount.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/messaging/bill_message.dart';
import 'package:flutter_app/src/models/bill.dart';
import 'package:flutter_app/src/models/bill_line_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('buildBillMessage', () {
    test('a bill with no bill-level discount and a 0% (null) GST', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 337,
        date: DateTime(2026, 10, 17),
        lineItems: const [
          BillLineItem(description: 'Cement', quantity: 20, rate: 450),
        ],
      );
      final msg = buildBillMessage(
        businessName: 'Sharma Hardware',
        bill: bill,
        directionLabel: 'Sales bill',
        billedToName: 'Sharma Traders',
      );

      expect(
        msg,
        'Hazri Khata — Sharma Hardware\n'
        'Sales bill #337 — Sharma Traders\n'
        '17 Oct 2026\n'
        '\n'
        '1. Cement x ₹450 = ₹9,000\n'
        '\n'
        'Item subtotal: ₹9,000\n'
        'Total: ₹9,000\n'
        '\n'
        'Thank you for your business!',
      );
      expect(msg, isNot(contains('Bill discount')));
      expect(msg, isNot(contains('GST')));
    });

    test('a line with its own discount shows a discount sub-line only on '
        'that line', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 1,
        date: DateTime(2026, 10, 17),
        lineItems: const [
          BillLineItem(description: 'Cement', quantity: 20, rate: 450),
          BillLineItem(
            description: 'Transport',
            quantity: 1,
            rate: 200,
            discount: Discount(type: DiscountType.percent, value: 5),
          ),
        ],
      );
      final msg = buildBillMessage(
        businessName: 'Biz',
        bill: bill,
        directionLabel: 'Sales bill',
        billedToName: 'Customer',
      );
      final lines = msg.split('\n');
      expect(lines[4], '1. Cement x ₹450 = ₹9,000');
      expect(lines[5], '2. Transport x ₹200 = ₹190');
      expect(lines[6], '   Discount: -5% (-₹10)');
    });

    test('a bill-level flat discount and a non-zero GST appear in order',
        () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 337,
        date: DateTime(2026, 10, 17),
        lineItems: const [
          BillLineItem(description: 'Cement', quantity: 20, rate: 450),
          BillLineItem(description: 'Transport', quantity: 1, rate: 200),
        ],
        discount: const Discount(type: DiscountType.flat, value: 500),
        gstPercent: 18,
      );
      final msg = buildBillMessage(
        businessName: 'Sharma Hardware',
        bill: bill,
        directionLabel: 'Sales bill',
        billedToName: 'Sharma Traders',
      );

      expect(msg, contains('Item subtotal: ₹9,200'));
      expect(msg, contains('Bill discount (-₹500): -₹500'));
      expect(msg, contains('GST (18%): +₹1,566'));
      expect(msg, contains('Total: ₹10,266'));
      // Order: subtotal, bill discount, GST, total - each strictly after
      // the one before it.
      final subtotalIdx = msg.indexOf('Item subtotal');
      final discountIdx = msg.indexOf('Bill discount');
      final gstIdx = msg.indexOf('GST');
      final totalIdx = msg.indexOf('Total:');
      expect(subtotalIdx, lessThan(discountIdx));
      expect(discountIdx, lessThan(gstIdx));
      expect(gstIdx, lessThan(totalIdx));
    });

    test('a purchase bill from a supplier uses the supplier-direction label',
        () {
      final bill = Bill(
        id: 'b1',
        partyId: 'supplier-1',
        billNumber: 42,
        date: DateTime(2026, 10, 17),
        lineItems: const [
          BillLineItem(description: 'Steel rods', quantity: 10, rate: 1000),
        ],
      );
      final msg = buildBillMessage(
        businessName: 'Sharma Hardware',
        bill: bill,
        directionLabel: 'Bill received',
        billedToName: 'Patel Steel Co.',
      );
      expect(msg, startsWith('Hazri Khata — Sharma Hardware\n'
          'Bill received #42 — Patel Steel Co.'));
    });

    test('a walk-in bill uses the customer name passed in, not a party',
        () {
      final bill = Bill(
        id: 'b1',
        billNumber: 5,
        date: DateTime(2026, 10, 17),
        lineItems: const [
          BillLineItem(description: 'Paint', quantity: 2, rate: 800),
        ],
        customerName: 'Walk-in Customer',
      );
      expect(bill.isWalkIn, isTrue);
      final msg = buildBillMessage(
        businessName: 'Biz',
        bill: bill,
        directionLabel: 'Sales bill',
        billedToName: 'Walk-in Customer',
      );
      expect(msg, contains('Sales bill #5 — Walk-in Customer'));
    });

    test('a rate that genuinely carries paise keeps two decimals', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 1,
        date: DateTime(2026, 10, 17),
        lineItems: const [
          BillLineItem(description: 'Item', quantity: 1, rate: 450.50),
        ],
      );
      final msg = buildBillMessage(
        businessName: 'Biz',
        bill: bill,
        directionLabel: 'Sales bill',
        billedToName: 'Customer',
      );
      expect(msg, contains('x ₹450.50 ='));
    });
  });
}
