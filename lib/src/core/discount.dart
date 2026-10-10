import '../models/converters.dart';
import 'enums.dart';

/// A discount amount together with how to read it.
///
/// A bare `double` cannot say whether `10` means ten rupees or ten percent,
/// and picking a default for whichever reading is "usual" would silently
/// misinterpret the other half of the time - so [type] and [value] always
/// travel together, never as two independently-nullable fields that could
/// disagree (a `value` with no `type,` or vice versa).
///
/// Used in exactly two places, at two different stages of the same bill:
/// `BillLineItem.discount` (knocked off that one line's own
/// `quantity * rate`) and `Bill.discount` (knocked off the sum of lines
/// that have already had their own discounts applied). See `Bill`'s class
/// doc comment for the exact order the two combine in - this class only
/// knows how to compute itself against whatever gross figure it is handed;
/// it has no opinion on which gross figure that should be.
class Discount {
  const Discount({required this.type, required this.value});

  final DiscountType type;

  /// A rupee figure when [type] is [DiscountType.flat]; a percentage point
  /// (`10` meaning 10%, not `0.1`) when [type] is [DiscountType.percent].
  ///
  /// Nothing here rejects a negative value or a percentage over 100 - the
  /// same precedent `Bill`'s original flat-only discount already set
  /// (a discount bigger than what it is applied against was always left to
  /// the repository's negative-total guard, not the model). See `Bill`'s
  /// class doc comment for exactly what changed in that guard's job now
  /// that discounts can be percentages and can apply at two levels.
  final double value;

  /// The rupee amount this discount removes from [gross] - the caller's
  /// own gross figure for [DiscountType.percent] (so the same `Discount`
  /// produces a different rupee amount against a different gross, by
  /// design: that is the entire point of a percentage), or [value] itself,
  /// unclamped, for [DiscountType.flat].
  double amountOff(double gross) => switch (type) {
        DiscountType.flat => value,
        DiscountType.percent => gross * value / 100,
      };

  Map<String, Object?> toMap() => {'type': type.code, 'value': value};

  /// Reads a `Discount` out of a stored map, or `null` if [raw] is `null` -
  /// the shape every optional nested field in this codebase's `fromMap`
  /// constructors follows (compare `LedgerEntry.fromMap`'s handling of its
  /// own optional nested data).
  static Discount? fromMap(Object? raw) {
    if (raw == null) return null;
    final map = raw as Map<String, Object?>;
    return Discount(
      type: DiscountType.fromCode(map['type'] as String? ?? 'flat'),
      value: asDouble(map['value']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Discount && other.type == type && other.value == value;

  @override
  int get hashCode => Object.hash(type, value);

  @override
  String toString() => 'Discount(${type.code}, $value)';
}
