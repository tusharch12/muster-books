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
    this.address,
    this.updatedAt,
  });

  final String id;
  final LedgerPartyType partyType;
  final String name;

  /// Always derived by summing entries, never typed in. A balance that can be
  /// edited directly stops matching its own history.
  ///
  /// Precisely: the sum of [LedgerEntry.signedAmount] over this party's
  /// entries **where [LedgerEntry.isVoided] is false**. A voided entry must
  /// stop counting toward this figure the moment it is voided - that is the
  /// entire point of voiding something rather than merely flagging it for
  /// attention - while the entry itself stays in the subcollection forever,
  /// with its [LedgerEntry.voidReason] and who/when, so the audit trail is
  /// never shorter than the true history.
  ///
  /// **For whoever implements the Firestore repository:** recomputing this
  /// cached figure after a void happens one of two ways - re-sum every
  /// non-voided entry for the party inside the same transaction that writes
  /// `voidedAt` (simple, always correct, costs a read of the whole
  /// subcollection), or apply the entry's *inverse* `signedAmount` to the
  /// cached [balance] at void time (cheap, but only correct if nothing else
  /// touched the balance between the entry being posted and being voided -
  /// get this wrong and the cache silently drifts from the sum of its own
  /// entries, which is the exact failure mode the top of `firestore.rules`
  /// already documents for the ordinary add/delete path). Prefer the re-sum
  /// unless the party's entry count makes that genuinely too expensive.
  final double balance;

  /// Set when [partyType] is [LedgerPartyType.worker].
  final String? linkedWorkerId;

  /// Optional, unvalidated at this layer - same house rule as [Worker.phone].
  final String? phone;

  /// Optional, unvalidated at this layer - same house rule as [phone] one
  /// field above and [Worker.phone]. Free text: this app has no reason to
  /// parse or format an address, only to store and redisplay whatever the
  /// owner typed.
  final String? address;

  final DateTime? updatedAt;

  LedgerParty copyWith({
    String? name,
    double? balance,
    String? linkedWorkerId,
    String? phone,
    String? address,
    DateTime? updatedAt,
  }) =>
      LedgerParty(
        id: id,
        partyType: partyType,
        name: name ?? this.name,
        balance: balance ?? this.balance,
        linkedWorkerId: linkedWorkerId ?? this.linkedWorkerId,
        phone: phone ?? this.phone,
        address: address ?? this.address,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toMap() => {
        'partyType': partyType.code,
        'name': name,
        'balance': balance,
        'linkedWorkerId': linkedWorkerId,
        'phone': phone,
        'address': address,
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
        address: map['address'] as String?,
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
    this.paymentMode,
    this.voidedAt,
    this.voidedBy,
    this.voidReason,
  });

  final String id;
  final String partyId;
  final LedgerEntryType type;
  final double amount;
  final LedgerDirection direction;
  final DateTime date;
  final String? note;

  /// Links an entry back to what caused it, e.g. a payroll payout, or a
  /// [Bill] when `refType == 'bill'`. A bill-backed entry is the one kind of
  /// entry [LedgerRepository.deleteEntry] must never reach - see that
  /// method's doc comment.
  final String? refType;
  final String? refId;

  final DateTime? createdAt;

  /// How the money moved - cash, UPI, bank transfer or cheque. Null for
  /// `advance`/`fine`/`deduction`, which never had a payment mode because no
  /// physical money moved. See [PaymentMode] for why this is a structured
  /// field rather than the first word of [note].
  final PaymentMode? paymentMode;

  /// Who reversed this entry, and when. Mirrors [PayrollResult.lockedAt] /
  /// `lockedBy` exactly: the presence of [voidedAt] is what makes an entry
  /// stop counting, the same way the presence of a payroll lock is what
  /// freezes a cycle.
  final DateTime? voidedAt;
  final String? voidedBy;

  /// Why this entry was voided. The repository contract requires this to be
  /// non-null whenever [voidedAt] is set, on the same terms as
  /// [PayrollRepository.unlock] requiring a reason - voiding a posted bill or
  /// payment is a legally-weighted reversal, not a quiet undo, and the model
  /// deliberately does not enforce that pairing itself (it must still be able
  /// to represent whatever a `fromMap` read hands back) so the enforcement
  /// point is the one method that can create this state:
  /// `LedgerRepository.voidEntry`.
  final String? voidReason;

  /// True once this entry has been voided.
  ///
  /// This is the switch [LedgerParty.balance] and any running statement must
  /// check: a voided entry's [signedAmount] stops counting toward both the
  /// moment this flips true, while the entry - amount, type, date, note, and
  /// now [voidReason] / `voidedBy` / [voidedAt] - stays visible forever. This
  /// is deliberately about keeping a trail, not erasing one: nothing in this
  /// model ever deletes a posted entry to correct it, voiding included.
  bool get isVoided => voidedAt != null;

  /// Signed effect on the running balance.
  ///
  /// A voided entry still answers this the same as it always did - the
  /// sign/amount arithmetic does not know about voiding - because the
  /// exclusion happens one level up, in [LedgerParty.balance] and in the
  /// statement, which must skip any entry where [isVoided] is true rather
  /// than ask this getter to silently return zero. Keeping the two concerns
  /// separate means a caller that forgets to check [isVoided] fails loudly
  /// (the balance is visibly wrong) instead of this getter quietly lying
  /// about what the entry itself says.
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
        'paymentMode': paymentMode?.code,
        'voidedAt': voidedAt,
        'voidedBy': voidedBy,
        'voidReason': voidReason,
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
        paymentMode: map['paymentMode'] == null
            ? null
            : PaymentMode.fromCode(map['paymentMode'] as String),
        voidedAt: asDateOrNull(map['voidedAt']),
        voidedBy: map['voidedBy'] as String?,
        voidReason: map['voidReason'] as String?,
      );
}
