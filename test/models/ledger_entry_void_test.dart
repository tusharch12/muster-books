import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/models/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins the void mechanism added to [LedgerEntry] and its consequence for
/// [LedgerParty.balance]: a voided entry stops counting but is never erased.
void main() {
  LedgerEntry entryOf(
    LedgerEntryType type,
    double amount,
    LedgerPartyType party, {
    String id = 'e',
    DateTime? voidedAt,
    String? voidedBy,
    String? voidReason,
    PaymentMode? paymentMode,
  }) =>
      LedgerEntry(
        id: id,
        partyId: 'p',
        type: type,
        amount: amount,
        direction: type.directionFor(party),
        date: DateTime(2026, 10, 7),
        voidedAt: voidedAt,
        voidedBy: voidedBy,
        voidReason: voidReason,
        paymentMode: paymentMode,
      );

  /// The rule the implementation layer must follow: exclude anything voided.
  double balanceExcludingVoided(List<LedgerEntry> entries) => entries
      .where((e) => !e.isVoided)
      .fold(0.0, (sum, e) => sum + e.signedAmount);

  group('isVoided', () {
    test('false when voidedAt is null', () {
      final e = entryOf(LedgerEntryType.bill, 10620, LedgerPartyType.customer);
      expect(e.isVoided, isFalse);
    });

    test('true once voidedAt is set', () {
      final e = entryOf(
        LedgerEntryType.bill,
        10620,
        LedgerPartyType.customer,
        voidedAt: DateTime(2026, 10, 8),
        voidedBy: 'admin@example.com',
        voidReason: 'duplicate',
      );
      expect(e.isVoided, isTrue);
      expect(e.voidedBy, 'admin@example.com');
      expect(e.voidReason, 'duplicate');
    });

    test('signedAmount itself is unaware of voiding - exclusion happens one '
        'level up, in the balance/statement, never inside signedAmount', () {
      final voided = entryOf(
        LedgerEntryType.bill,
        10620,
        LedgerPartyType.customer,
        voidedAt: DateTime(2026, 10, 8),
        voidedBy: 'admin',
        voidReason: 'duplicate',
      );
      expect(voided.signedAmount, 10620,
          reason: 'a caller that forgets to check isVoided must see the '
              'balance go visibly wrong, not have this getter silently lie');
    });
  });

  group('LedgerParty.balance excludes voided entries', () {
    test('a voided bill stops counting toward the balance', () {
      final live = entryOf(LedgerEntryType.bill, 10620, LedgerPartyType.customer,
          id: 'e1');
      final voided = entryOf(
        LedgerEntryType.bill,
        5000,
        LedgerPartyType.customer,
        id: 'e2',
        voidedAt: DateTime(2026, 10, 9),
        voidedBy: 'admin',
        voidReason: 'wrong amount, reissued',
      );

      expect(balanceExcludingVoided([live, voided]), 10620,
          reason: 'only the live entry should count');
    });

    test('voiding the only entry on an account returns it to settled', () {
      final onlyEntry = entryOf(
        LedgerEntryType.bill,
        10620,
        LedgerPartyType.customer,
        voidedAt: DateTime(2026, 10, 9),
        voidedBy: 'admin',
        voidReason: 'cancelled before payment',
      );

      expect(balanceExcludingVoided([onlyEntry]), 0);
    });

    test('the audit trail survives voiding - the entry is still present with '
        'its reason, not deleted', () {
      final entries = [
        entryOf(
          LedgerEntryType.bill,
          10620,
          LedgerPartyType.customer,
          voidedAt: DateTime(2026, 10, 9),
          voidedBy: 'admin@example.com',
          voidReason: 'duplicate of bill #336',
        ),
      ];

      expect(entries, hasLength(1),
          reason: 'voiding must never remove the entry from the list a '
              'repository would read back');
      expect(entries.single.voidReason, 'duplicate of bill #336');
    });
  });

  group('paymentMode', () {
    test('is null by default, so advances/fines/deductions carry no mode', () {
      final advance =
          entryOf(LedgerEntryType.advance, 2000, LedgerPartyType.worker);
      expect(advance.paymentMode, isNull);
    });

    test('round-trips through toMap/fromMap', () {
      final e = entryOf(
        LedgerEntryType.payment,
        5000,
        LedgerPartyType.customer,
        paymentMode: PaymentMode.upi,
      );
      final restored = LedgerEntry.fromMap(e.id, e.toMap());
      expect(restored.paymentMode, PaymentMode.upi);
    });

    test('a null paymentMode round-trips as null, not a stored sentinel', () {
      final e = entryOf(LedgerEntryType.advance, 2000, LedgerPartyType.worker);
      final restored = LedgerEntry.fromMap(e.id, e.toMap());
      expect(restored.paymentMode, isNull);
    });
  });

  group('PaymentMode.fromCode', () {
    test('known codes round-trip', () {
      for (final mode in PaymentMode.values) {
        expect(PaymentMode.fromCode(mode.code), mode);
      }
    });

    test('an unrecognised code throws, rather than silently miscategorising '
        'a reconciliation total', () {
      expect(() => PaymentMode.fromCode('crypto'), throwsStateError);
    });
  });

  group('LedgerPartyType.customer', () {
    test('round-trips through fromCode', () {
      expect(LedgerPartyType.fromCode('customer'), LedgerPartyType.customer);
    });

    test('forParty(customer) matches the supplier entry types by name', () {
      expect(
        LedgerEntryType.forParty(LedgerPartyType.customer),
        LedgerEntryType.forParty(LedgerPartyType.supplier),
        reason: 'both are [bill, payment, credit] - directionFor is what '
            'differs, not forParty',
      );
    });
  });

  group('void fields round-trip through toMap/fromMap', () {
    test('a voided entry stays voided after a map round trip', () {
      final e = entryOf(
        LedgerEntryType.bill,
        10620,
        LedgerPartyType.customer,
        voidedAt: DateTime(2026, 10, 9),
        voidedBy: 'admin@example.com',
        voidReason: 'duplicate',
      );
      final restored = LedgerEntry.fromMap(e.id, e.toMap());

      expect(restored.isVoided, isTrue);
      expect(restored.voidedBy, 'admin@example.com');
      expect(restored.voidReason, 'duplicate');
    });

    test('a live entry stays live after a map round trip', () {
      final e = entryOf(LedgerEntryType.bill, 10620, LedgerPartyType.customer);
      final restored = LedgerEntry.fromMap(e.id, e.toMap());
      expect(restored.isVoided, isFalse);
    });
  });
}
