import 'bill_line_item.dart';
import 'converters.dart';

/// A bill posted on a [LedgerParty] account - a sales invoice when the party
/// is a [LedgerPartyType.customer], a recorded purchase bill when the party
/// is a [LedgerPartyType.supplier]. One model for both, symmetrically: the
/// owner confirmed GST reference fields and line items are wanted on either
/// direction of billing, and the only thing that differs between "I billed
/// them" and "they billed me" is which party the [partyId] points at - see
/// [LedgerEntryType.forParty]'s doc comment for why that distinction lives on
/// the party, not on a second bill type.
///
/// **GST is reference-only.** [gstin] and [taxAmount] exist so a bill can
/// record what was printed on a paper invoice or quoted by a supplier, for
/// lookup later. Nothing in this model or anywhere near it computes tax:
/// no CGST/SGST/IGST split, no HSN/SAC codes, no rate engine, no rounding
/// rule. If this app is ever used to issue a legal GST tax invoice, that is a
/// different and larger piece of work - see section 2.10 of
/// `docs/billing-discussion.md` for exactly how large.
///
/// **A bill posts exactly one [LedgerEntry]**, of type
/// `LedgerEntryType.bill`, linked back by `refType == 'bill'` and
/// `refId == bill.id`. That entry's `amount` must equal this bill's [total]
/// - the post-discount figure - because the ledger only ever needs to know
/// what the account was charged, not how that figure was built up from lines.
/// Posting the bill document and its ledger entry is one atomic unit (a
/// Firestore repository concern, not this model's); so is voiding one, which
/// must void both the [Bill] and its linked [LedgerEntry] together, in the
/// same transaction - a bill that reads as voided while its entry still
/// counts toward the party's [LedgerParty.balance] is exactly the drift this
/// app has been careful to avoid everywhere else (see [LedgerEntry.isVoided]
/// and [LedgerParty.balance]'s doc comments).
class Bill {
  const Bill({
    required this.id,
    required this.partyId,
    required this.billNumber,
    required this.date,
    required this.lineItems,
    this.discount,
    this.gstin,
    this.taxAmount,
    this.note,
    this.createdAt,
    this.createdBy,
    this.voidedAt,
    this.voidedBy,
    this.voidReason,
  });

  final String id;

  /// The [LedgerParty] this bill is against - a customer being invoiced, or
  /// a supplier whose bill is being recorded.
  final String partyId;

  /// **PROVISIONAL - read this before relying on it for anything legal.**
  ///
  /// Today this is nothing more than a per-business sequential integer,
  /// meant only to give a bill the short, tappable identity the owner's
  /// reference screenshots showed ("Bill #337") - see section 9 of
  /// `docs/billing-discussion.md`. The actual counter - how a number is
  /// claimed, and how two offline devices are kept from claiming the same
  /// one - is a Firestore repository concern and is deliberately not decided
  /// here; see section 2.2 of `docs/billing-discussion.md` for the shape of
  /// that problem and the strategies it lays out.
  ///
  /// **This has NOT been checked against GST's gapless, per-financial-year
  /// numbering rule (CGST Rule 46), and it almost certainly does not satisfy
  /// it as a bare sequential integer with no financial-year marker.** If this
  /// app is ever used by a GST-registered business to issue a legal tax
  /// invoice, this field and the counter behind it must be revisited first -
  /// do not assume a passing `dart analyze` means this is settled.
  final int billNumber;

  final DateTime date;

  /// What was billed. Never empty in practice, though nothing here enforces
  /// that - an empty list is a `0`-amount bill, which is a UI/repository
  /// validation question, not a model invariant.
  final List<BillLineItem> lineItems;

  /// A flat rupee amount taken off [subtotal], or null for no discount.
  ///
  /// Chosen over a percentage deliberately: a flat amount composes with any
  /// mix of line rates with no rounding ambiguity, and section 2.7 of
  /// `docs/billing-discussion.md` already flags invoice-level percentage
  /// discounts as the one place a tax consequence can quietly go wrong -
  /// a risk worth avoiding given this model computes no tax at all and so
  /// could not catch that kind of error even if it wanted to. This field
  /// only ever reduces [total]; it has no effect on [taxAmount], which stays
  /// exactly what was typed in regardless of any discount applied here -
  /// nothing in this model implies [taxAmount] was recalculated against the
  /// discounted figure.
  final double? discount;

  /// Reference only - see the class doc comment. Unvalidated, like every
  /// other free-form identifier in this codebase (`Worker.phone`,
  /// `LedgerParty.phone`).
  final String? gstin;

  /// Reference only - whatever tax figure was printed or quoted. Not derived
  /// from [lineItems], [discount] or any rate, and not included in [total]
  /// below: the ledger entry this bill posts is the commercial amount owed,
  /// and mixing a reference-only tax figure into that would be computing
  /// tax by accident, which is precisely what this model promises not to do.
  final double? taxAmount;

  final String? note;

  final DateTime? createdAt;

  /// Who posted this bill - a normal user or an admin; both may, per the
  /// owner's confirmed decision that bills and payments post immediately
  /// behind a confirm dialog, not a review queue. Stamp the actor string
  /// (`Session.actor`), never a live reference to a user document - see the
  /// note on `AppUser` membership: a removed user's document is gone, and an
  /// audit trail must not go with it.
  final String? createdBy;

  /// Who voided this bill, and when. Same shape, same reasoning, as
  /// [LedgerEntry.voidedAt]: presence is the switch, the record stays
  /// forever. See [isVoided].
  final DateTime? voidedAt;
  final String? voidedBy;

  /// Required by the repository contract whenever [voidedAt] is set, on the
  /// same terms as [LedgerEntry.voidReason] - not enforced by this
  /// constructor, because a `fromMap` read must be able to represent
  /// whatever is actually stored. The one path that may create a voided
  /// `Bill` is the repository's void method, and that is where the
  /// requirement is enforced.
  final String? voidReason;

  /// Sum of every line's `quantity * rate`, before [discount]. Derived, not
  /// stored - the same reasoning as `LedgerParty.balance`: a subtotal that
  /// could be typed independently of the lines that are supposed to add up
  /// to it is a subtotal that can drift from its own evidence. If this ever
  /// needs to be cached for a list screen that cannot afford to re-walk every
  /// bill's lines, cache it the way `LedgerParty.balance` is cached - as a
  /// value recomputed inside the same transaction that writes the lines,
  /// never typed in independently - rather than adding a second source of
  /// truth here.
  double get subtotal => lineItems.fold(0.0, (sum, l) => sum + l.amount);

  /// [subtotal] minus [discount]. This, not [subtotal], is the figure this
  /// bill's linked [LedgerEntry] must carry as its `amount` - the ledger only
  /// ever needs to know what the account now owes (or is owed), which is the
  /// post-discount total, not how the bill arrived at it.
  double get total => subtotal - (discount ?? 0);

  /// True once this bill has been voided. See the class doc comment for what
  /// voiding must do to the linked [LedgerEntry] in lockstep.
  bool get isVoided => voidedAt != null;

  Bill copyWith({
    List<BillLineItem>? lineItems,
    double? discount,
    String? gstin,
    double? taxAmount,
    String? note,
    DateTime? voidedAt,
    String? voidedBy,
    String? voidReason,
  }) =>
      Bill(
        id: id,
        partyId: partyId,
        billNumber: billNumber,
        date: date,
        lineItems: lineItems ?? this.lineItems,
        discount: discount ?? this.discount,
        gstin: gstin ?? this.gstin,
        taxAmount: taxAmount ?? this.taxAmount,
        note: note ?? this.note,
        createdAt: createdAt,
        createdBy: createdBy,
        voidedAt: voidedAt ?? this.voidedAt,
        voidedBy: voidedBy ?? this.voidedBy,
        voidReason: voidReason ?? this.voidReason,
      );

  Map<String, Object?> toMap() => {
        'partyId': partyId,
        'billNumber': billNumber,
        'date': date,
        'lineItems': [for (final l in lineItems) l.toMap()],
        'discount': discount,
        'gstin': gstin,
        'taxAmount': taxAmount,
        'note': note,
        'createdAt': createdAt,
        'createdBy': createdBy,
        'voidedAt': voidedAt,
        'voidedBy': voidedBy,
        'voidReason': voidReason,
      };

  factory Bill.fromMap(String id, Map<String, Object?> map) => Bill(
        id: id,
        partyId: map['partyId'] as String? ?? '',
        billNumber: asInt(map['billNumber']),
        date: asDate(map['date']),
        lineItems: [
          for (final raw in (map['lineItems'] as List? ?? const []))
            BillLineItem.fromMap(raw as Map<String, Object?>),
        ],
        discount:
            map['discount'] == null ? null : asDouble(map['discount']),
        gstin: map['gstin'] as String?,
        taxAmount:
            map['taxAmount'] == null ? null : asDouble(map['taxAmount']),
        note: map['note'] as String?,
        createdAt: asDateOrNull(map['createdAt']),
        createdBy: map['createdBy'] as String?,
        voidedAt: asDateOrNull(map['voidedAt']),
        voidedBy: map['voidedBy'] as String?,
        voidReason: map['voidReason'] as String?,
      );
}
