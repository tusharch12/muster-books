// `BillExport` is built off the device, so it is worth testing directly -
// same reasoning `muster_export_test.dart` already follows for
// `MusterExport`: a PDF that throws at save time (an overflowing table, a
// bad format string) is worse than no PDF at all, and this exercises every
// branch the doc comment on `BillExport` promises: a sales bill, a purchase
// bill with its own per-line discount AND a bill-level one AND GST, and a
// voided bill's banner.

import 'package:flutter_app/src/core/discount.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/models/bill.dart';
import 'package:flutter_app/src/models/bill_line_item.dart';
import 'package:flutter_app/src/ui/ledger/bill_export.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // `BillExport.buildPdf` loads its embedded font off the Flutter asset
  // bundle (see its doc comment) - needs a binding, same as any other
  // `rootBundle.load` call in a test.
  TestWidgetsFlutterBinding.ensureInitialized();

  void expectValidPdf(List<int> bytes) {
    expect(bytes.length, greaterThan(200));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  }

  test('a plain sales bill with no discount and no GST renders fine', () async {
    final bill = Bill(
      id: 'b1',
      partyId: 'cust_1',
      billNumber: 101,
      date: DateTime(2026, 10, 10),
      lineItems: const [
        BillLineItem(description: 'Labour', quantity: 2, rate: 1000),
      ],
    );

    final bytes = await BillExport.buildPdf(
      bill,
      businessName: 'Demo Works',
      billedToName: 'Rao Construction',
    );
    expectValidPdf(bytes);
  });

  test('a purchase bill with its own per-line discount, a bill-level '
      'discount and GST all at once renders fine', () async {
    final bill = Bill(
      id: 'b2',
      partyId: 'sup_1',
      billNumber: 102,
      date: DateTime(2026, 10, 11),
      lineItems: const [
        BillLineItem(
          description: 'Cement',
          quantity: 10,
          rate: 450,
          discount: Discount(type: DiscountType.flat, value: 50),
        ),
        BillLineItem(
          description: 'Steel rods',
          quantity: 5,
          rate: 900,
          discount: Discount(type: DiscountType.percent, value: 5),
        ),
      ],
      discount: const Discount(type: DiscountType.percent, value: 10),
      gstin: '27AAAAA0000A1Z5',
      gstPercent: 18,
      externalReference: 'INV-4821',
      note: 'October delivery',
      createdBy: 'Owner',
    );

    final bytes = await BillExport.buildPdf(
      bill,
      businessName: 'Demo Works',
      billedToName: 'ABC Traders',
    );
    expectValidPdf(bytes);
  });

  test('a voided bill still renders, with its voided banner', () async {
    final bill = Bill(
      id: 'b3',
      partyId: 'cust_1',
      billNumber: 103,
      date: DateTime(2026, 10, 5),
      lineItems: const [
        BillLineItem(description: 'Repair', quantity: 1, rate: 2500),
      ],
      voidedAt: DateTime(2026, 10, 6),
      voidedBy: 'Owner',
      voidReason: 'Posted against the wrong customer',
    );

    final bytes = await BillExport.buildPdf(
      bill,
      businessName: 'Demo Works',
      billedToName: 'Rao Construction',
    );
    expectValidPdf(bytes);
  });

  test('a walk-in bill with no party has nothing passed for billedToName, '
      'and still renders', () async {
    final bill = Bill(
      id: 'b4',
      billNumber: 104,
      date: DateTime(2026, 10, 12),
      lineItems: const [
        BillLineItem(description: 'Paint', quantity: 4, rate: 1200),
      ],
      customerName: 'Walk-in Customer',
    );
    expect(bill.isWalkIn, isTrue);

    final bytes = await BillExport.buildPdf(bill, businessName: 'Demo Works');
    expectValidPdf(bytes);
  });
}
