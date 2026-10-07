import '../core/attendance_cycle.dart';
import '../core/enums.dart';
import 'converters.dart';

/// A person whose attendance is tracked.
///
/// Workers are never hard-deleted once they have payroll history. Leaving the
/// job sets [exitDate] and flips [archived], which keeps every past cycle
/// intact while removing them from the Today screen.
class Worker {
  const Worker({
    required this.id,
    required this.name,
    required this.wageType,
    required this.joiningDate,
    this.phone,
    this.code,
    this.photoUrl,
    this.exitDate,
    this.archived = false,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;

  /// Which payroll calculator pays this worker. The attendance record itself
  /// is identical either way.
  final WageType wageType;

  final DateTime joiningDate;

  /// Null while still employed.
  final DateTime? exitDate;

  final String? phone;

  /// Short human code shown in lists, useful when two workers share a name.
  final String? code;

  final String? photoUrl;
  final bool archived;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isActive => !archived && exitDate == null;

  /// Whether attendance may be marked for this worker on [date]. Guards the
  /// "marked before joining" and "marked after exit" cases at the source.
  bool isEmployedOn(DateTime date) {
    final d = dateOnly(date);
    if (d.isBefore(dateOnly(joiningDate))) return false;
    if (exitDate != null && d.isAfter(dateOnly(exitDate!))) return false;
    return true;
  }

  Worker copyWith({
    String? name,
    WageType? wageType,
    DateTime? joiningDate,
    DateTime? exitDate,
    bool clearExitDate = false,
    String? phone,
    String? code,
    String? photoUrl,
    bool? archived,
    DateTime? updatedAt,
  }) =>
      Worker(
        id: id,
        name: name ?? this.name,
        wageType: wageType ?? this.wageType,
        joiningDate: joiningDate ?? this.joiningDate,
        exitDate: clearExitDate ? null : (exitDate ?? this.exitDate),
        phone: phone ?? this.phone,
        code: code ?? this.code,
        photoUrl: photoUrl ?? this.photoUrl,
        archived: archived ?? this.archived,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'wageType': wageType.code,
        'joiningDate': joiningDate,
        'exitDate': exitDate,
        'phone': phone,
        'code': code,
        'photoUrl': photoUrl,
        'archived': archived,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory Worker.fromMap(String id, Map<String, Object?> map) => Worker(
        id: id,
        name: map['name'] as String? ?? '',
        wageType: WageType.fromCode(map['wageType'] as String? ?? 'monthly'),
        joiningDate: asDate(map['joiningDate']),
        exitDate: asDateOrNull(map['exitDate']),
        phone: map['phone'] as String?,
        code: map['code'] as String?,
        photoUrl: map['photoUrl'] as String?,
        archived: asBool(map['archived']),
        createdAt: asDateOrNull(map['createdAt']),
        updatedAt: asDateOrNull(map['updatedAt']),
      );
}
