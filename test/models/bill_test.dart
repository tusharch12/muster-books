import 'package:flutter_app/src/models/bill.dart';
import 'package:flutter_app/src/models/bill_line_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BillLineItem', () {
    test('amount is quantity times rate, derived not stored', () {
      const line = BillLineItem(description: 'Cement', quantity: 20, rate: 450);
      expect(line.amount, 9000);
    });

    test('round-trips through toMap/fromMap', () {
      const line =
          BillLineItem(description: '20kg cement bags', quantity: 20, rate: 450);
      final restored = BillLineItem.fromMap(line.toMap());

      expect(restored.description, line.description);
      expect(restored.quantity, line.quantity);
      expect(restored.rate, line.rate);
      expect(restored.amount, line.amount);
    });
  });

  group('Bill.subtotal and Bill.total', () {
    Bill billOf(List<BillLineItem> lines, {double? discount}) => Bill(
          id: 'b1',
          partyId: 'p1',
          billNumber: 1,
          date: DateTime(2026, 10, 7),
          lineItems: lines,
          discount: discount,
        );

    test('subtotal is the sum of every line amount', () {
      final bill = billOf(const [
        BillLineItem(description: 'Cement', quantity: 20, rate: 450),
        BillLineItem(description: 'Labour', quantity: 2, rate: 600),
      ]);

      expect(bill.subtotal, 9000 + 1200);
    });

    test('total equals subtotal when there is no discount', () {
      final bill = billOf(const [
        BillLineItem(description: 'Cement', quantity: 20, rate: 450),
      ]);

      expect(bill.total, bill.subtotal);
      expect(bill.total, 9000);
    });

    test('a discount reduces total but never touches subtotal', () {
      final bill = billOf(
        const [BillLineItem(description: 'Cement', quantity: 20, rate: 450)],
        discount: 500,
      );

      expect(bill.subtotal, 9000);
      expect(bill.total, 8500);
    });

    test('an empty line list is a zero-amount bill, not an error', () {
      final bill = billOf(const []);
      expect(bill.subtotal, 0);
      expect(bill.total, 0);
    });

    test('taxAmount is reference-only and never folds into total', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 1,
        date: DateTime(2026, 10, 7),
        lineItems: const [
          BillLineItem(description: 'Cement', quantity: 20, rate: 450),
        ],
        gstin: '27AAAAA0000A1Z5',
        taxAmount: 1620,
      );

      expect(bill.total, 9000,
          reason: 'taxAmount is printed/quoted reference data, not added in');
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

  group('Bill round-trips through toMap/fromMap, including line items', () {
    test('every field survives the trip', () {
      final bill = Bill(
        id: 'b1',
        partyId: 'p1',
        billNumber: 337,
        date: DateTime(2026, 10, 7),
        lineItems: const [
          BillLineItem(description: 'Cement', quantity: 20, rate: 450),
          BillLineItem(description: 'Labour', quantity: 2, rate: 600),
        ],
        discount: 500,
        gstin: '27AAAAA0000A1Z5',
        taxAmount: 1620,
        note: 'Bn Sharma Ji',
        createdAt: DateTime(2026, 10, 7, 10, 30),
        createdBy: 'owner@example.com',
      );

      final restored = Bill.fromMap(bill.id, bill.toMap());

      expect(restored.partyId, bill.partyId);
      expect(restored.billNumber, bill.billNumber);
      expect(restored.date, bill.date);
      expect(restored.lineItems.length, 2);
      expect(restored.subtotal, bill.subtotal);
      expect(restored.discount, bill.discount);
      expect(restored.total, bill.total);
      expect(restored.gstin, bill.gstin);
      expect(restored.taxAmount, bill.taxAmount);
      expect(restored.note, bill.note);
      expect(restored.createdBy, bill.createdBy);
      expect(restored.isVoided, isFalse);
    });
  });
}
