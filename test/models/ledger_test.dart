import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/models/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins [LedgerParty.address] - optional, unvalidated, same house rule as
/// [LedgerParty.phone].
void main() {
  group('LedgerParty.address', () {
    test('round-trips through toMap/fromMap', () {
      const party = LedgerParty(
        id: 'p1',
        partyType: LedgerPartyType.supplier,
        name: 'Sharma Cement Store',
        phone: '9876543210',
        address: 'Shop 4, Main Market, Ranchi',
      );

      final restored = LedgerParty.fromMap('p1', party.toMap());

      expect(restored.phone, party.phone);
      expect(restored.address, party.address);
    });

    test('a null address round-trips as null, not a stored sentinel', () {
      const party = LedgerParty(
        id: 'p1',
        partyType: LedgerPartyType.customer,
        name: 'Rakesh Traders',
      );

      final restored = LedgerParty.fromMap('p1', party.toMap());

      expect(restored.address, isNull);
    });

    test('copyWith sets address without disturbing other fields', () {
      const party = LedgerParty(
        id: 'p1',
        partyType: LedgerPartyType.customer,
        name: 'Rakesh Traders',
      );

      final updated = party.copyWith(address: '12 Station Road');

      expect(updated.address, '12 Station Road');
      expect(updated.name, party.name);
    });
  });
}
