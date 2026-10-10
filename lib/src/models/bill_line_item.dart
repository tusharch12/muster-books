import '../core/discount.dart';
import 'converters.dart';

/// One line of a [Bill]: what was sold or bought, how many, at what rate,
/// and - now - whether that specific line carries its own discount.
///
/// Still deliberately small: no per-line tax rate, no HSN/SAC code. GST is
/// computed once, at the bill level, against the already-item-discounted
/// total (see `Bill`'s class doc comment) - a per-line tax rate would mean
/// a mixed-rate bill, which is a real GST concept this app does not model,
/// so a line item has nothing to carry tax-wise beyond its own amount.
class BillLineItem {
  const BillLineItem({
    required this.description,
    required this.quantity,
    required this.rate,
    this.discount,
  });

  /// Free text - "20 kg cement", "AMC - October". No item master exists yet;
  /// see the note on `Reading A`/2.11 in `docs/billing-discussion.md` if one
  /// is ever added, at which point this field is where a picked item's name
  /// would land anyway, so nothing here needs to change for that.
  final String description;

  final double quantity;

  /// Price per unit of [quantity]. Not tax-inclusive or -exclusive by any
  /// enforced rule - GST is calculated on top of the fully-discounted bill
  /// total (see `Bill`'s class doc comment), not baked into this rate, so
  /// whichever convention the owner types in is the one that is stored.
  final double rate;

  /// This line's own discount, taken off its own [grossAmount] only - never
  /// off any other line, and never the same rupee or percentage as
  /// `Bill.discount`, which is a second, separate discount applied later to
  /// the sum of every line's [netAmount]. Null means this line has no
  /// discount of its own, which is the common case; most bills only ever
  /// need a bill-level discount, and this field exists for the specific
  /// case where one line - "that one item, reduced" - needs to be called
  /// out separately from the rest.
  ///
  /// Nothing here stops `discount.value` from exceeding [grossAmount] (for
  /// a flat discount) or 100 (for a percentage) - see [Discount.value]'s
  /// doc comment for why that is left to the repository layer, the same
  /// place the original flat-only bill discount's over-size guard already
  /// lived.
  final Discount? discount;

  /// `quantity * rate` - this line's gross amount, before its own
  /// [discount] is taken off. Derived, never stored, for the same reason
  /// `Bill.grossSubtotal` is derived from the list of lines: a line total
  /// that can be typed independently of its own quantity and rate is a line
  /// total that can silently disagree with its own inputs.
  ///
  /// This is the "lineGross" of the computation order documented on
  /// `Bill`'s class doc comment.
  double get grossAmount => quantity * rate;

  /// [grossAmount] minus this line's own [discount] (zero if there is
  /// none) - the "lineNet" of the computation order documented on `Bill`'s
  /// class doc comment, and the figure that actually feeds `Bill.
  /// itemSubtotal`. Unclamped: a discount larger than [grossAmount] drives
  /// this negative, which is exactly what the bill-level negative-total
  /// guard (implemented in the repository layer, not here) must now also
  /// be able to catch at the line level - see `Bill`'s class doc comment.
  double get netAmount =>
      grossAmount - (discount?.amountOff(grossAmount) ?? 0);

  BillLineItem copyWith({
    String? description,
    double? quantity,
    double? rate,
    Discount? discount,
  }) =>
      BillLineItem(
        description: description ?? this.description,
        quantity: quantity ?? this.quantity,
        rate: rate ?? this.rate,
        discount: discount ?? this.discount,
      );

  Map<String, Object?> toMap() => {
        'description': description,
        'quantity': quantity,
        'rate': rate,
        'discount': discount?.toMap(),
      };

  factory BillLineItem.fromMap(Map<String, Object?> map) => BillLineItem(
        description: map['description'] as String? ?? '',
        quantity: asDouble(map['quantity']),
        rate: asDouble(map['rate']),
        discount: Discount.fromMap(map['discount']),
      );
}
