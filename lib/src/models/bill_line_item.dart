import 'converters.dart';

/// One line of a [Bill]: what was sold or bought, how many, and at what rate.
///
/// Deliberately the smallest shape that supports a real bill. There is no
/// per-line tax rate, no HSN/SAC code, and no per-line discount - GST is a
/// reference field on [Bill] itself, not a computed engine (see [Bill]'s doc
/// comment), so a line item has nothing to carry tax-wise beyond its own
/// amount.
class BillLineItem {
  const BillLineItem({
    required this.description,
    required this.quantity,
    required this.rate,
  });

  /// Free text - "20 kg cement", "AMC - October". No item master exists yet;
  /// see the note on `Reading A`/2.11 in `docs/billing-discussion.md` if one
  /// is ever added, at which point this field is where a picked item's name
  /// would land anyway, so nothing here needs to change for that.
  final String description;

  final double quantity;

  /// Price per unit of [quantity]. Not tax-inclusive or -exclusive by any
  /// enforced rule - that distinction is a GST-engine concern this app does
  /// not implement (see [Bill.taxAmount]), so whichever convention the owner
  /// types in is the one that is stored.
  final double rate;

  /// `quantity * rate`. Derived, never stored, for the same reason
  /// [Bill.amount] is derived from the list of lines: a line total that can
  /// be typed independently of its own quantity and rate is a line total that
  /// can silently disagree with its own inputs.
  double get amount => quantity * rate;

  BillLineItem copyWith({
    String? description,
    double? quantity,
    double? rate,
  }) =>
      BillLineItem(
        description: description ?? this.description,
        quantity: quantity ?? this.quantity,
        rate: rate ?? this.rate,
      );

  Map<String, Object?> toMap() => {
        'description': description,
        'quantity': quantity,
        'rate': rate,
      };

  factory BillLineItem.fromMap(Map<String, Object?> map) => BillLineItem(
        description: map['description'] as String? ?? '',
        quantity: asDouble(map['quantity']),
        rate: asDouble(map['rate']),
      );
}
