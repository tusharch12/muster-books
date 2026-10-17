import '../core/discount.dart';
import 'bill_line_item.dart';
import 'converters.dart';

/// A bill posted on a [LedgerParty] account - a sales invoice when the party
/// is a [LedgerPartyType.customer], a recorded purchase bill when the party
/// is a [LedgerPartyType.supplier]. One model for both, symmetrically: the
/// owner confirmed GST fields and line items are wanted on either direction
/// of billing, and the only thing that differs between "I billed them" and
/// "they billed me" is which party the [partyId] points at - see
/// [LedgerEntryType.forParty]'s doc comment for why that distinction lives on
/// the party, not on a second bill type.
///
/// **GST is now a real calculation, not a reference figure.** This
/// supersedes §2.3 of `docs/billing-requirements.md`, which had locked
/// `taxAmount` as a typed-in number with no arithmetic behind it. The owner
/// reopened that decision: [gstPercent] is now the one real INPUT (e.g.
/// `18.0`), and [taxAmount] is DERIVED from it - never stored, never typed
/// in directly, and always in agreement with the bill it describes, which a
/// reference figure could never promise. [gstin] is unchanged: still a free
/// reference string, still unvalidated, still carrying no arithmetic of its
/// own.
///
/// **The computation order below is locked, not a convenience default.**
/// Item-discount-then-bill-discount-then-tax is one reading among several
/// equally plausible ones (discount the raw total then tax; tax then
/// discount; discount only at the bill level and ignore item discounts
/// entirely) and every one of those alternatives gives a different final
/// number for the same inputs. This is the one actually implemented, by
/// [grossSubtotal], [itemSubtotal], [subtotalAfterDiscount], [taxAmount]
/// and [total] below, in exactly this order:
///
/// ```
/// For each line item:
///   lineGross = quantity * rate                          (BillLineItem.grossAmount)
///   lineNet   = lineGross - line's own discount, if any  (BillLineItem.netAmount)
///
/// itemSubtotal          = sum of every line's lineNet
/// subtotalAfterDiscount = itemSubtotal - this bill's own discount, if any
/// taxAmount             = subtotalAfterDiscount * (gstPercent ?? 0) / 100
/// total                 = subtotalAfterDiscount + taxAmount
/// ```
///
/// Two things fall out of that order and are easy to get backwards:
///
///  * **The bill-level [discount] is taken off [itemSubtotal] (the sum of
///    already-item-discounted lines), never off [grossSubtotal] (the raw,
///    pre-item-discount sum).** An item discount means "this specific thing
///    costs less"; a bill discount means "take more off the whole deal
///    besides that." Applying the bill discount against [grossSubtotal]
///    instead would silently re-discount whatever the item discounts
///    already removed - the one reading of "stacking two discounts" that
///    double-counts.
///  * **Tax is calculated on [subtotalAfterDiscount] and is ADDED into
///    [total].** This is the owner's explicit instruction superseding the
///    old "GST never folds into the commercial total" rule in §2.3 - a
///    bill's [total] must now be what the party actually owes including
///    tax, because the ledger entry this bill posts (see below) carries
///    [total] verbatim and nothing downstream of it recomputes tax a
///    second time.
///
/// **A discount can now be flat or percentage, at both levels.** See
/// [Discount]/[DiscountType]. This supersedes §2.2 of
/// `docs/billing-requirements.md`, which had ruled percentage out
/// specifically because an invoice-level percentage discount could
/// silently go wrong against a tax figure this model computed no part of.
/// That risk is closed differently now: tax is computed from
/// [subtotalAfterDiscount], so a percentage discount flows into the tax
/// calculation correctly by construction, rather than being avoided.
///
/// **A bill posts exactly one [LedgerEntry] - unless [isWalkIn].** The
/// normal case links back by `refType == 'bill'` and `refId == bill.id`,
/// of type `LedgerEntryType.bill`, whose `amount` must equal this bill's
/// [total] - the fully-discounted, tax-inclusive figure - because the ledger
/// only ever needs to know what the account was charged, not how that
/// figure was built up from lines. Posting the bill document and its ledger
/// entry is one atomic unit (a Firestore repository concern, not this
/// model's); so is voiding one, which must void both the [Bill] and its
/// linked [LedgerEntry] together, in the same transaction - a bill that
/// reads as voided while its entry still counts toward the party's
/// [LedgerParty.balance] is exactly the drift this app has been careful to
/// avoid everywhere else (see [LedgerEntry.isVoided] and
/// [LedgerParty.balance]'s doc comments). A **walk-in** bill ([isWalkIn])
/// has no [LedgerParty] to post an entry against at all - it is paid in
/// full at the moment of billing, by design, so there is no balance for an
/// entry to move.
///
/// **The negative-total guard's job got bigger, not different.** A
/// previous QA pass found that an over-sized discount could drive [total]
/// negative, inverting the ledger direction if posted verbatim; the fix
/// rejects that at the repository layer (`FakeBillRepository.createBill`,
/// `FirebaseBillRepository.createBill`), not here. That guard still has
/// what it needs: [subtotalAfterDiscount] is the figure to check for "this
/// bill's own discount exceeds what it is applied against" (it mirrors
/// [total] whenever [gstPercent] is null, and stays meaningful even when
/// it is not, since tax is computed from it and so can only make a
/// negative figure more negative, never mask it), and each line's
/// [BillLineItem.netAmount] is now the equivalent check at the item level.
/// A repository that only checks `total < 0` after this change will still
/// catch the end result, but will not be able to say *which* discount -
/// an item's or the bill's - caused it; see this class's final report for
/// the exact recommendation.
class Bill {
  const Bill({
    required this.id,
    this.partyId,
    required this.billNumber,
    required this.date,
    required this.lineItems,
    this.discount,
    this.gstin,
    this.gstPercent,
    this.externalReference,
    this.customerName,
    this.customerPhone,
    this.note,
    this.createdAt,
    this.createdBy,
    this.voidedAt,
    this.voidedBy,
    this.voidReason,
  });

  final String id;

  /// The [LedgerParty] this bill is against - a customer being invoiced, or
  /// a supplier whose bill is being recorded. Null for a **walk-in** bill -
  /// see [isWalkIn] and [customerName] - the one case where a sales bill
  /// exists with no tracked account behind it at all.
  final String? partyId;

  /// Set only when [isWalkIn] - the name typed directly on a walk-in bill,
  /// since there is no [LedgerParty] to read it from. Required by the UI for
  /// a walk-in bill (every bill names who it was billed to, one way or the
  /// other); never set for a bill with a real [partyId].
  final String? customerName;

  /// Optional, same house rule as every other free-form phone field
  /// (`Worker.phone`, `LedgerParty.phone`) - unvalidated here, never set for
  /// a bill with a real [partyId].
  final String? customerPhone;

  /// True for a walk-in sale: billed and paid in full at the moment of
  /// billing, with no [LedgerParty] account to track a balance on and so no
  /// linked [LedgerEntry] either - see the class doc comment's "exactly one
  /// LedgerEntry" rule, which this is the one deliberate exception to.
  /// Customer-direction only; there is no walk-in concept for a purchase
  /// bill, which always needs a real supplier account to reconcile against.
  bool get isWalkIn => partyId == null;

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

  /// The number already printed on someone else's paper - never this app's
  /// own. [billNumber] above is this app's own identity for the bill;
  /// this is the opposite kind of number, and the two must never be
  /// confused for each other.
  ///
  /// Meaningful only for a bill against a [LedgerPartyType.supplier]: when
  /// the business records a purchase bill, the supplier has already put a
  /// real number on their own invoice, and that is the number needed to
  /// reconcile against the physical paper later - [billNumber]'s internal
  /// counter has nothing to do with the supplier's numbering and cannot
  /// stand in for it. **Not applicable for a bill against a
  /// [LedgerPartyType.customer]** - a sales bill is issued BY this business,
  /// so there is no "someone else's number" to record; the UI must never
  /// show this field for a customer bill.
  ///
  /// Free text, optional, unvalidated - the supplier's own numbering scheme
  /// is theirs to define, not this app's to constrain. Null whenever no
  /// such number was given (every sales bill, and any purchase bill where
  /// the owner simply hasn't typed one in); a null value here must never
  /// block a bill from posting - see the class doc comment's negative-total
  /// guard for the only thing that does.
  final String? externalReference;

  final DateTime date;

  /// What was billed. Never empty in practice, though nothing here enforces
  /// that - an empty list is a `0`-amount bill, which is a UI/repository
  /// validation question, not a model invariant.
  final List<BillLineItem> lineItems;

  /// This bill's own discount, applied to [itemSubtotal] - the sum of
  /// lines that have already had their own per-line discount taken off -
  /// not to [grossSubtotal]. See the class doc comment for exactly why that
  /// order is locked.
  ///
  /// Can be flat or percentage ([DiscountType]) as of the owner's decision
  /// superseding §2.2 of `docs/billing-requirements.md`, which had locked
  /// this to flat-only. Null means no bill-level discount - [total] then
  /// equals [itemSubtotal] plus tax. Nothing here stops `discount.value`
  /// from exceeding [itemSubtotal] (flat) or 100 (percent); see
  /// [subtotalAfterDiscount]'s doc comment for how that is still caught,
  /// one layer up.
  final Discount? discount;

  /// Reference only, exactly as it always was - see the class doc comment.
  /// Unvalidated, like every other free-form identifier in this codebase
  /// (`Worker.phone`, `LedgerParty.phone`). Unlike [gstPercent] below, this
  /// field is not part of any calculation and never will be - a GSTIN is an
  /// identity string, not a number to compute with.
  final String? gstin;

  /// The GST rate to apply, e.g. `18.0` for 18% - the one real INPUT behind
  /// [taxAmount] now that GST is calculated rather than typed in as a bare
  /// reference figure (see the class doc comment). This REPLACES the old
  /// `taxAmount` input field outright; there is no migrated or compatible
  /// reading of an old stored `taxAmount` value as a rate, because the two
  /// are different units (a rupee figure vs. a percentage) and no live data
  /// exists yet to migrate (see `docs/billing-requirements.md`'s status -
  /// this is a demo app with seed/fake data only).
  ///
  /// Null (or any bill where this is never set) means no tax is added -
  /// [taxAmount] then reads as exactly `0`, and [total] equals
  /// [subtotalAfterDiscount]. A business that is not GST-registered, or an
  /// owner who has simply not entered a rate yet, must never have a rate
  /// assumed on their behalf.
  final double? gstPercent;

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

  /// Sum of every line's raw `quantity * rate`, before ANY discount at
  /// either level - the "lineGross" total from the class doc comment,
  /// summed. This is **not** what [discount] is ever applied against; it
  /// exists for a UI that wants to show "items, before any discount" as its
  /// own line, separate from [itemSubtotal]. Derived, not stored - the same
  /// reasoning as `LedgerParty.balance`: a subtotal that could be typed
  /// independently of the lines that are supposed to add up to it is a
  /// subtotal that can drift from its own evidence.
  double get grossSubtotal =>
      lineItems.fold(0.0, (sum, l) => sum + l.grossAmount);

  /// Sum of every line's [BillLineItem.netAmount] - i.e. after each line's
  /// own discount has already been taken off, but before this bill's own
  /// [discount]. This is the "itemSubtotal" of the class doc comment's
  /// locked order, and the figure [discount] is actually applied against.
  double get itemSubtotal => lineItems.fold(0.0, (sum, l) => sum + l.netAmount);

  /// [itemSubtotal] minus this bill's own [discount] (zero if there is
  /// none) - the "subtotalAfterDiscount" of the class doc comment's locked
  /// order, and the figure [taxAmount] is calculated against.
  ///
  /// This is the figure the negative-total guard (repository layer, not
  /// this model) should check to catch a bill-level discount that exceeds
  /// what it is applied against - independently of [total], which can
  /// still be negative or still be non-negative depending on [gstPercent]
  /// even when this is fine, but can never be made non-negative by tax
  /// alone once this itself has gone negative, since [taxAmount] is a
  /// fixed proportion of it and keeps the same sign.
  double get subtotalAfterDiscount =>
      itemSubtotal - (discount?.amountOff(itemSubtotal) ?? 0);

  /// GST on [subtotalAfterDiscount] at [gstPercent] - see the class doc
  /// comment for the exact order this sits in. DERIVED, never stored: the
  /// one thing the old reference-only `taxAmount` field could do that this
  /// can't is quietly disagree with the bill it was supposedly describing,
  /// which is exactly the failure mode this change closes. `0` whenever
  /// [gstPercent] is null.
  double get taxAmount => subtotalAfterDiscount * (gstPercent ?? 0) / 100;

  /// [subtotalAfterDiscount] plus [taxAmount] - the figure this bill's
  /// linked [LedgerEntry] must carry as its `amount`. Tax is ADDED here now,
  /// per the owner's explicit instruction superseding the old rule that it
  /// never folded into the commercial total - the ledger only ever needs to
  /// know what the account was charged, and that charge now includes tax.
  double get total => subtotalAfterDiscount + taxAmount;

  /// True once this bill has been voided. See the class doc comment for what
  /// voiding must do to the linked [LedgerEntry] in lockstep.
  bool get isVoided => voidedAt != null;

  Bill copyWith({
    List<BillLineItem>? lineItems,
    Discount? discount,
    String? gstin,
    double? gstPercent,
    String? externalReference,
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
        gstPercent: gstPercent ?? this.gstPercent,
        externalReference: externalReference ?? this.externalReference,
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
        'discount': discount?.toMap(),
        'gstin': gstin,
        'gstPercent': gstPercent,
        'externalReference': externalReference,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'note': note,
        'createdAt': createdAt,
        'createdBy': createdBy,
        'voidedAt': voidedAt,
        'voidedBy': voidedBy,
        'voidReason': voidReason,
      };

  factory Bill.fromMap(String id, Map<String, Object?> map) => Bill(
        id: id,
        // Not `?? ''`: an empty string and "no party at all" (a walk-in
        // bill) are different things, and `isWalkIn` needs to tell them
        // apart - see that getter's doc comment.
        partyId: map['partyId'] as String?,
        billNumber: asInt(map['billNumber']),
        date: asDate(map['date']),
        lineItems: [
          for (final raw in (map['lineItems'] as List? ?? const []))
            BillLineItem.fromMap(raw as Map<String, Object?>),
        ],
        discount: Discount.fromMap(map['discount']),
        gstin: map['gstin'] as String?,
        gstPercent:
            map['gstPercent'] == null ? null : asDouble(map['gstPercent']),
        externalReference: map['externalReference'] as String?,
        customerName: map['customerName'] as String?,
        customerPhone: map['customerPhone'] as String?,
        note: map['note'] as String?,
        createdAt: asDateOrNull(map['createdAt']),
        createdBy: map['createdBy'] as String?,
        voidedAt: asDateOrNull(map['voidedAt']),
        voidedBy: map['voidedBy'] as String?,
        voidReason: map['voidReason'] as String?,
      );
}
