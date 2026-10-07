import '../core/enums.dart';
import 'converters.dart';

/// The computed outcome of one worker's cycle.
///
/// Produced by the payroll calculator and, once paid, frozen into Firestore.
/// The presence of [lockedAt] is what freezes a cycle: attendance for a
/// locked cycle becomes read-only, and unlocking is an audited admin action.
class PayrollResult {
  const PayrollResult({
    required this.workerId,
    required this.cycleKey,
    required this.wageType,
    required this.counts,
    required this.otHours,
    required this.eligibleDays,
    required this.perDay,
    required this.lopDays,
    required this.basePay,
    required this.otPay,
    required this.advances,
    required this.deductions,
    this.lockedAt,
    this.lockedBy,
  });

  final String workerId;
  final String cycleKey;
  final WageType wageType;

  /// How many days landed on each status. Statuses with no days may be absent
  /// from the map; use [countOf].
  final Map<AttendanceStatus, int> counts;

  final double otHours;

  /// Calendar days of the cycle this worker was actually employed for.
  /// Pro-rates mid-cycle joiners and leavers with no special case.
  final int eligibleDays;

  /// Monthly: salary divided by the divisor. Daily: the day wage itself.
  final double perDay;

  /// Loss-of-pay days. Monthly workers only; always 0 for daily.
  final double lopDays;

  /// Pay before overtime and before ledger settlement.
  final double basePay;

  final double otPay;

  /// Pulled from the worker's ledger for this cycle.
  final double advances;
  final double deductions;

  final DateTime? lockedAt;
  final String? lockedBy;

  int countOf(AttendanceStatus s) => counts[s] ?? 0;

  /// Days with no mark at all. Never counted as absent - an unmarked day is
  /// unknown, and showing it as a deduction would be wrong.
  int get notMarkedDays {
    final marked = counts.values.fold(0, (a, b) => a + b);
    final gap = eligibleDays - marked;
    return gap > 0 ? gap : 0;
  }

  double get workedDays => counts.entries
      .fold(0.0, (sum, e) => sum + e.key.workedDays * e.value);

  double get grossPay => basePay + otPay;

  double get netPay => grossPay - advances - deductions;

  bool get isLocked => lockedAt != null;

  String get id => '${workerId}_$cycleKey';

  PayrollResult copyWith({
    double? advances,
    double? deductions,
    DateTime? lockedAt,
    String? lockedBy,
  }) =>
      PayrollResult(
        workerId: workerId,
        cycleKey: cycleKey,
        wageType: wageType,
        counts: counts,
        otHours: otHours,
        eligibleDays: eligibleDays,
        perDay: perDay,
        lopDays: lopDays,
        basePay: basePay,
        otPay: otPay,
        advances: advances ?? this.advances,
        deductions: deductions ?? this.deductions,
        lockedAt: lockedAt ?? this.lockedAt,
        lockedBy: lockedBy ?? this.lockedBy,
      );

  Map<String, Object?> toMap() => {
        'workerId': workerId,
        'cycleKey': cycleKey,
        'wageType': wageType.code,
        'counts': {
          for (final e in counts.entries) e.key.code: e.value,
        },
        'otHours': otHours,
        'eligibleDays': eligibleDays,
        'perDay': perDay,
        'lopDays': lopDays,
        'basePay': basePay,
        'otPay': otPay,
        'advances': advances,
        'deductions': deductions,
        'grossPay': grossPay,
        'netPay': netPay,
        'lockedAt': lockedAt,
        'lockedBy': lockedBy,
      };

  factory PayrollResult.fromMap(Map<String, Object?> map) {
    final rawCounts = (map['counts'] as Map?) ?? const {};
    return PayrollResult(
      workerId: map['workerId'] as String? ?? '',
      cycleKey: map['cycleKey'] as String? ?? '',
      wageType: WageType.fromCode(map['wageType'] as String? ?? 'monthly'),
      counts: {
        for (final e in rawCounts.entries)
          AttendanceStatus.fromCode(e.key as String): asInt(e.value),
      },
      otHours: asDouble(map['otHours']),
      eligibleDays: asInt(map['eligibleDays']),
      perDay: asDouble(map['perDay']),
      lopDays: asDouble(map['lopDays']),
      basePay: asDouble(map['basePay']),
      otPay: asDouble(map['otPay']),
      advances: asDouble(map['advances']),
      deductions: asDouble(map['deductions']),
      lockedAt: asDateOrNull(map['lockedAt']),
      lockedBy: map['lockedBy'] as String?,
    );
  }
}
