import '../core/enums.dart';
import 'converters.dart';

/// An account the business runs with one party.
///
/// Worker advances and supplier accounts are the same problem, so they share
/// this one type, discriminated by [partyType]. One convention holds for
/// both: a positive [balance] means **the party owes the business**, and a
/// negative balance means the business owes the party. A worker who has taken
/// an advance is positive; a supplier with an unpaid bill is negative. Only
/// the on-screen wording differs between them.
class LedgerParty {
  const LedgerParty({
    required this.id,
    required this.partyType,
    required this.name,
    this.balance = 0,
    this.linkedWorkerId,
    this.phone,
    this.updatedAt,
  });

  final String id;
  final LedgerPartyType partyType;
  final String name;

  /// Always derived by summing entries, never typed in. A balance that can be
  /// edited directly stops matching its own history.
  final double balance;

  /// Set when [partyType] is [LedgerPartyType.worker].
  final String? linkedWorkerId;

  /// Optional, unvalidated at this layer - same house rule as [Worker.phone].
  final String? phone;

  final DateTime? updatedAt;

  LedgerParty copyWith({
    String? name,
    double? balance,
    String? linkedWorkerId,
    String? phone,
    DateTime? updatedAt,
  }) =>
      LedgerParty(
        id: id,
        partyType: partyType,
        name: name ?? this.name,
        balance: balance ?? this.balance,
        linkedWorkerId: linkedWorkerId ?? this.linkedWorkerId,
        phone: phone ?? this.phone,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toMap() => {
        'partyType': partyType.code,
        'name': name,
        'balance': balance,
        'linkedWorkerId': linkedWorkerId,
        'phone': phone,
        'updatedAt': updatedAt,
      };

  factory LedgerParty.fromMap(String id, Map<String, Object?> map) =>
      LedgerParty(
        id: id,
        partyType:
            LedgerPartyType.fromCode(map['partyType'] as String? ?? 'worker'),
        name: map['name'] as String? ?? '',
        balance: asDouble(map['balance']),
        linkedWorkerId: map['linkedWorkerId'] as String?,
        phone: map['phone'] as String?,
        updatedAt: asDateOrNull(map['updatedAt']),
      );
}

/// One dated transaction on a [LedgerParty].
class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.partyId,
    required this.type,
    required this.amount,
    required this.direction,
    required this.date,
    this.note,
    this.refType,
    this.refId,
    this.createdAt,
  });

  final String id;
  final String partyId;
  final LedgerEntryType type;
  final double amount;
  final LedgerDirection direction;
  final DateTime date;
  final String? note;

  /// Links an entry back to what caused it, e.g. a payroll payout.
  final String? refType;
  final String? refId;

  final DateTime? createdAt;

  /// Signed effect on the running balance.
  double get signedAmount =>
      direction == LedgerDirection.debit ? amount : -amount;

  Map<String, Object?> toMap() => {
        'partyId': partyId,
        'type': type.code,
        'amount': amount,
        'direction': direction.code,
        'date': date,
        'note': note,
        'refType': refType,
        'refId': refId,
        'createdAt': createdAt,
      };

  factory LedgerEntry.fromMap(String id, Map<String, Object?> map) =>
      LedgerEntry(
        id: id,
        partyId: map['partyId'] as String? ?? '',
        type: LedgerEntryType.fromCode(map['type'] as String? ?? 'advance'),
        amount: asDouble(map['amount']),
        direction:
            LedgerDirection.fromCode(map['direction'] as String? ?? 'debit'),
        date: asDate(map['date']),
        note: map['note'] as String?,
        refType: map['refType'] as String?,
        refId: map['refId'] as String?,
        createdAt: asDateOrNull(map['createdAt']),
      );
}
