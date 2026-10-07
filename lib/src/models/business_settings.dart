import '../core/enums.dart';
import 'converters.dart';

/// Business-wide payroll policy. One document per business.
class BusinessSettings {
  const BusinessSettings({
    this.weeklyOffDays = const [DateTime.sunday],
    this.cycleStartDay = 1,
    this.salaryDivisor = SalaryDivisor.calendar,
    this.otMultiplier = 1.5,
    this.allowBackdateDays = 7,
    this.sandwichRule = false,
    this.dailyWageWeeklyOffPaid = false,
    this.currencySymbol = '₹',
  });

  /// Weekday numbers as `DateTime.monday`..`DateTime.sunday` (1..7).
  final List<int> weeklyOffDays;

  /// 1 for a calendar month. 26 for a 26th-to-25th payroll cycle.
  final int cycleStartDay;

  final SalaryDivisor salaryDivisor;

  /// Applied to the derived hourly rate, not entered separately.
  final double otMultiplier;

  /// How many days back the owner may still mark. Forgotten days are normal;
  /// silent rewrites of old history are not.
  final int allowBackdateDays;

  /// When on, being absent either side of a weekly off or holiday makes that
  /// off-day unpaid too. Off by default - see the spec's note on the
  /// calendar-divisor consequence.
  final bool sandwichRule;

  /// Daily wage is paid per day worked, so weekly offs are unpaid by default.
  final bool dailyWageWeeklyOffPaid;

  final String currencySymbol;

  bool isWeeklyOff(DateTime date) => weeklyOffDays.contains(date.weekday);

  BusinessSettings copyWith({
    List<int>? weeklyOffDays,
    int? cycleStartDay,
    SalaryDivisor? salaryDivisor,
    double? otMultiplier,
    int? allowBackdateDays,
    bool? sandwichRule,
    bool? dailyWageWeeklyOffPaid,
    String? currencySymbol,
  }) =>
      BusinessSettings(
        weeklyOffDays: weeklyOffDays ?? this.weeklyOffDays,
        cycleStartDay: cycleStartDay ?? this.cycleStartDay,
        salaryDivisor: salaryDivisor ?? this.salaryDivisor,
        otMultiplier: otMultiplier ?? this.otMultiplier,
        allowBackdateDays: allowBackdateDays ?? this.allowBackdateDays,
        sandwichRule: sandwichRule ?? this.sandwichRule,
        dailyWageWeeklyOffPaid:
            dailyWageWeeklyOffPaid ?? this.dailyWageWeeklyOffPaid,
        currencySymbol: currencySymbol ?? this.currencySymbol,
      );

  Map<String, Object?> toMap() => {
        'weeklyOffDays': weeklyOffDays,
        'cycleStartDay': cycleStartDay,
        'salaryDivisor': salaryDivisor.code,
        'otMultiplier': otMultiplier,
        'allowBackdateDays': allowBackdateDays,
        'sandwichRule': sandwichRule,
        'dailyWageWeeklyOffPaid': dailyWageWeeklyOffPaid,
        'currencySymbol': currencySymbol,
      };

  factory BusinessSettings.fromMap(Map<String, Object?> map) =>
      BusinessSettings(
        weeklyOffDays: (map['weeklyOffDays'] as List?)
                ?.map((e) => asInt(e))
                .toList() ??
            const [DateTime.sunday],
        cycleStartDay: asInt(map['cycleStartDay'], 1),
        salaryDivisor:
            SalaryDivisor.fromCode(map['salaryDivisor'] as String? ?? 'calendar'),
        otMultiplier: asDouble(map['otMultiplier'], 1.5),
        allowBackdateDays: asInt(map['allowBackdateDays'], 7),
        sandwichRule: asBool(map['sandwichRule']),
        dailyWageWeeklyOffPaid: asBool(map['dailyWageWeeklyOffPaid']),
        currencySymbol: map['currencySymbol'] as String? ?? '₹',
      );
}
