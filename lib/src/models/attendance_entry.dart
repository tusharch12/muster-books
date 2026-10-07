import '../core/attendance_cycle.dart';
import '../core/enums.dart';
import 'converters.dart';

/// One worker's mark for one day.
///
/// The document id is composite - `{workerId}_{yyyyMMdd}` - which makes
/// marking the same worker twice on one day structurally impossible, and
/// means a *missing* document naturally reads as "not marked" rather than
/// needing its own status value. Nothing in the app may treat absence of a
/// record as [AttendanceStatus.absent].
class AttendanceEntry {
  const AttendanceEntry({
    required this.workerId,
    required this.date,
    required this.cycleKey,
    required this.status,
    required this.markedBy,
    required this.markedAt,
    this.otHours = 0,
    this.note,
    this.jobId,
    this.editedBy,
    this.editedAt,
    this.editCount = 0,
  });

  final String workerId;
  final DateTime date;

  /// `2026-10` - the payroll cycle this day is filed under.
  final String cycleKey;

  final AttendanceStatus status;

  /// Overtime is an add-on, not a status. It may sit on any status,
  /// including a holiday.
  final double otHours;

  final String? note;

  /// Which job or site this day's work was supplied to.
  ///
  /// Reserved, and unused by attendance itself. Job-work billing needs to ask
  /// "how many worker-days did we supply to this client?", which the worker id
  /// alone cannot answer. Nullable and additive now so that question stays
  /// answerable later without migrating historical attendance.
  final String? jobId;

  final String markedBy;
  final DateTime markedAt;
  final String? editedBy;
  final DateTime? editedAt;
  final int editCount;

  /// `2026-10-07`
  String get dateKey => dateKeyOf(date);

  String get id => docIdFor(workerId, date);

  /// The composite document id. Deterministic, so a re-mark overwrites rather
  /// than duplicating.
  static String docIdFor(String workerId, DateTime date) =>
      '${workerId}_${compactDateOf(date)}';

  AttendanceEntry copyWith({
    AttendanceStatus? status,
    double? otHours,
    String? note,
    String? jobId,
    String? editedBy,
    DateTime? editedAt,
    int? editCount,
  }) =>
      AttendanceEntry(
        workerId: workerId,
        date: date,
        cycleKey: cycleKey,
        status: status ?? this.status,
        otHours: otHours ?? this.otHours,
        note: note ?? this.note,
        jobId: jobId ?? this.jobId,
        markedBy: markedBy,
        markedAt: markedAt,
        editedBy: editedBy ?? this.editedBy,
        editedAt: editedAt ?? this.editedAt,
        editCount: editCount ?? this.editCount,
      );

  Map<String, Object?> toMap() => {
        'workerId': workerId,
        'date': date,
        'dateKey': dateKey,
        'cycleKey': cycleKey,
        'status': status.code,
        'workedDays': status.workedDays,
        'otHours': otHours,
        'note': note,
        'jobId': jobId,
        'markedBy': markedBy,
        'markedAt': markedAt,
        'editedBy': editedBy,
        'editedAt': editedAt,
        'editCount': editCount,
      };

  factory AttendanceEntry.fromMap(Map<String, Object?> map) => AttendanceEntry(
        workerId: map['workerId'] as String? ?? '',
        date: asDate(map['date'] ?? map['dateKey']),
        cycleKey: map['cycleKey'] as String? ?? '',
        status: AttendanceStatus.fromCode(map['status'] as String? ?? 'A'),
        otHours: asDouble(map['otHours']),
        note: map['note'] as String?,
        jobId: map['jobId'] as String?,
        markedBy: map['markedBy'] as String? ?? '',
        markedAt: asDateOrNull(map['markedAt']) ?? asDate(map['date']),
        editedBy: map['editedBy'] as String?,
        editedAt: asDateOrNull(map['editedAt']),
        editCount: asInt(map['editCount']),
      );
}

/// Append-only audit record. Written on every change to an existing mark, so
/// a disputed day can always be traced back to who changed it and when.
class AttendanceLog {
  const AttendanceLog({
    required this.id,
    required this.workerId,
    required this.dateKey,
    required this.newStatus,
    required this.changedBy,
    required this.changedAt,
    this.oldStatus,
    this.reason,
  });

  final String id;
  final String workerId;
  final String dateKey;
  final AttendanceStatus? oldStatus;
  final AttendanceStatus newStatus;
  final String changedBy;
  final DateTime changedAt;
  final String? reason;

  Map<String, Object?> toMap() => {
        'workerId': workerId,
        'dateKey': dateKey,
        'oldStatus': oldStatus?.code,
        'newStatus': newStatus.code,
        'changedBy': changedBy,
        'changedAt': changedAt,
        'reason': reason,
      };

  factory AttendanceLog.fromMap(String id, Map<String, Object?> map) =>
      AttendanceLog(
        id: id,
        workerId: map['workerId'] as String? ?? '',
        dateKey: map['dateKey'] as String? ?? '',
        oldStatus: map['oldStatus'] == null
            ? null
            : AttendanceStatus.fromCode(map['oldStatus'] as String),
        newStatus:
            AttendanceStatus.fromCode(map['newStatus'] as String? ?? 'A'),
        changedBy: map['changedBy'] as String? ?? '',
        changedAt: asDate(map['changedAt']),
        reason: map['reason'] as String?,
      );
}

/// A declared non-working day. Paid for monthly workers; unpaid for daily
/// workers unless they actually worked it.
class Holiday {
  const Holiday({required this.date, required this.name});

  final DateTime date;
  final String name;

  String get id => dateKeyOf(date);

  Map<String, Object?> toMap() => {'date': date, 'name': name};

  factory Holiday.fromMap(String id, Map<String, Object?> map) => Holiday(
        date: asDateOrNull(map['date']) ?? dateFromKey(id),
        name: map['name'] as String? ?? '',
      );
}
