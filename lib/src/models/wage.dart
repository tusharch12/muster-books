import '../core/attendance_cycle.dart';
import '../core/enums.dart';
import 'converters.dart';

/// One period of a worker's pay rate.
///
/// Wages are append-only. A raise writes a new [Wage] and closes the previous
/// one with [effectiveTo]; it never overwrites the old amount. That is what
/// stops a rate change made today from silently rewriting last cycle's
/// payroll, and it lets a mid-cycle raise be paid as two pro-rated segments.
class Wage {
  const Wage({
    required this.id,
    required this.wageType,
    required this.amount,
    required this.effectiveFrom,
    this.otHourlyRate,
    this.effectiveTo,
  });

  final String id;
  final WageType wageType;

  /// Monthly salary for [WageType.monthly], per-day wage for [WageType.daily].
  final double amount;

  /// Daily workers only. Monthly workers derive their overtime rate from
  /// salary, so this stays null for them.
  final double? otHourlyRate;

  final DateTime effectiveFrom;

  /// Null means this is the current rate.
  final DateTime? effectiveTo;

  bool coversDate(DateTime date) {
    final d = dateOnly(date);
    if (d.isBefore(dateOnly(effectiveFrom))) return false;
    if (effectiveTo != null && d.isAfter(dateOnly(effectiveTo!))) return false;
    return true;
  }

  Map<String, Object?> toMap() => {
        'wageType': wageType.code,
        'amount': amount,
        'otHourlyRate': otHourlyRate,
        'effectiveFrom': effectiveFrom,
        'effectiveTo': effectiveTo,
      };

  factory Wage.fromMap(String id, Map<String, Object?> map) => Wage(
        id: id,
        wageType: WageType.fromCode(map['wageType'] as String? ?? 'monthly'),
        amount: asDouble(map['amount']),
        otHourlyRate: map['otHourlyRate'] == null
            ? null
            : asDouble(map['otHourlyRate']),
        effectiveFrom: asDate(map['effectiveFrom']),
        effectiveTo: asDateOrNull(map['effectiveTo']),
      );
}
