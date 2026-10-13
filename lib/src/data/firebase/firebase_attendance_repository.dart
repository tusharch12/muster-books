import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../models/attendance_entry.dart';
import '../../repositories/repositories.dart';
import 'firestore_codec.dart';
import 'firestore_refs.dart';
import 'resilient_snapshots.dart';

/// Firestore [AttendanceRepository].
///
/// ### Why this class avoids `runTransaction`
///
/// Attendance is marked standing in a yard with one bar of signal or none.
/// Firestore transactions require a round trip and **fail offline**; a
/// [WriteBatch] is queued by the local cache and commits atomically whenever
/// the network returns. So the audit-on-overwrite flow is "read the previous
/// value (cache-tolerant), then one batch containing both the new mark and its
/// log". The batch is what guarantees the log cannot be lost without the mark
/// also being lost.
///
/// ### Document ids
///
/// Every write addresses `AttendanceEntry.docIdFor(workerId, date)` -
/// `{workerId}_{yyyyMMdd}`. `add()` is never used, so marking the same worker
/// twice on one day is structurally impossible rather than merely guarded.
class FirebaseAttendanceRepository implements AttendanceRepository {
  FirebaseAttendanceRepository(this._refs);

  final FirestoreRefs _refs;

  /// Firestore caps a batch at 500 writes. A mark plus its log is 2, so this
  /// leaves headroom for a "Mark All Present" over a large crew.
  static const int _batchLimit = 400;

  /// Written alongside each log so an entry edit, a cleared mark and a payroll
  /// unlock can be told apart in the audit trail. Unknown to
  /// `AttendanceLog.fromMap`, which ignores it - the model stays SDK-free.
  static const String actionEdit = 'edit';
  static const String actionClear = 'clear';

  Query<Map<String, dynamic>> _dayQuery(DateTime date) => _refs.attendance
      .where('dateKey', isEqualTo: dateKeyOf(date))
      .orderBy('workerId');

  @override
  Stream<List<AttendanceEntry>> watchDay(DateTime date) =>
      _dayQuery(date).snapshotsResilient().map(_toEntries);

  @override
  Future<List<AttendanceEntry>> getDay(DateTime date) async =>
      _toEntries(await queryTolerant(_dayQuery(date)));

  @override
  Future<List<AttendanceEntry>> getCycle(String cycleKey) async =>
      _toEntries(await queryTolerant(
        _refs.attendance
            .where('cycleKey', isEqualTo: cycleKey)
            .orderBy('workerId'),
      ));

  @override
  Future<List<AttendanceEntry>> getWorkerCycle(
    String workerId,
    String cycleKey,
  ) async =>
      _toEntries(await queryTolerant(
        _refs.attendance
            .where('cycleKey', isEqualTo: cycleKey)
            .where('workerId', isEqualTo: workerId)
            .orderBy('dateKey'),
      ));

  List<AttendanceEntry> _toEntries(QuerySnapshot<Map<String, dynamic>> snap) =>
      snap.docs
          .map((d) => AttendanceEntry.fromMap(d.data()))
          .toList(growable: false);

  /// Writes one mark, auditing an overwrite.
  @override
  Future<void> mark(AttendanceEntry entry, {String? reason}) async {
    final ref = _refs.attendanceDoc(entry.id);
    final snap = await getTolerant(ref);
    final previous =
        snap.exists ? AttendanceEntry.fromMap(dataOf(snap)) : null;

    final batch = _refs.db.batch();
    final staged = _stageMark(
      batch,
      entry: entry,
      previous: previous,
      reason: reason,
    );
    if (staged == 0) return;
    await batch.commit();
  }

  /// Batched write behind "Mark All Present".
  ///
  /// One `WriteBatch` per chunk, not a loop of individual `set`s: 25+ workers
  /// as 25 separate round trips is slow online and non-atomic offline, where a
  /// partially applied day is exactly the state nobody can reason about.
  ///
  /// Previous values are fetched one query per distinct day (not one `get` per
  /// worker), which is where the `dateKey asc, workerId asc` index earns its
  /// keep, so overwrites are still audited at bulk scale.
  @override
  Future<void> markBulk(
    List<AttendanceEntry> entries, {
    String? reason,
  }) async {
    if (entries.isEmpty) return;

    final previous = await _previousFor(entries);

    var batch = _refs.db.batch();
    var staged = 0;
    for (final entry in entries) {
      staged += _stageMark(
        batch,
        entry: entry,
        previous: previous[entry.id],
        reason: reason,
      );
      if (staged >= _batchLimit) {
        await batch.commit();
        batch = _refs.db.batch();
        staged = 0;
      }
    }
    if (staged > 0) await batch.commit();
  }

  /// Existing marks for the days touched by [entries], keyed by document id.
  Future<Map<String, AttendanceEntry>> _previousFor(
    List<AttendanceEntry> entries,
  ) async {
    final wanted = {for (final e in entries) e.id};
    final dateKeys = {for (final e in entries) e.dateKey};
    final result = <String, AttendanceEntry>{};

    for (final dateKey in dateKeys) {
      final snap = await queryTolerant(
        _refs.attendance.where('dateKey', isEqualTo: dateKey),
      );
      for (final doc in snap.docs) {
        if (wanted.contains(doc.id)) {
          result[doc.id] = AttendanceEntry.fromMap(doc.data());
        }
      }
    }
    return result;
  }

  /// Stages one mark (and its audit log when the status moves) onto [batch].
  ///
  /// Returns how many writes were staged, so the caller can respect the batch
  /// limit. Returns 0 when the mark is identical to what is already stored -
  /// re-tapping "Present" on an already-present worker should not inflate
  /// `editCount` or spam the audit trail.
  int _stageMark(
    WriteBatch batch, {
    required AttendanceEntry entry,
    required AttendanceEntry? previous,
    String? reason,
  }) {
    final ref = _refs.attendanceDoc(entry.id);

    if (previous == null) {
      batch.set(
        ref,
        toFirestore({...entry.toMap(), 'markedAt': serverNow()}),
      );
      return 1;
    }

    final statusChanged = previous.status != entry.status;
    final changed = statusChanged ||
        previous.otHours != entry.otHours ||
        previous.note != entry.note;
    if (!changed) return 0;

    // Keep the original authorship; an edit records itself separately.
    final data = {...entry.toMap()}
      ..['markedBy'] = previous.markedBy
      ..['markedAt'] = previous.markedAt
      ..['editedBy'] = entry.editedBy ?? entry.markedBy
      ..['editedAt'] = serverNow()
      ..['editCount'] = previous.editCount + 1;

    batch.set(ref, toFirestore(data));
    if (!statusChanged) return 1;

    batch.set(
      _refs.attendanceLog.doc(),
      _logMap(
        workerId: entry.workerId,
        dateKey: entry.dateKey,
        oldStatus: previous.status,
        newStatus: entry.status,
        changedBy: entry.editedBy ?? entry.markedBy,
        reason: reason,
        action: actionEdit,
      ),
    );
    return 2;
  }

  /// Removes a mark, returning the day to "not marked".
  ///
  /// The deletion itself is audited - an unmarked day and a day someone
  /// deleted the mark from look identical in `attendance`, so the log is the
  /// only record that it ever existed.
  @override
  Future<void> clearMark(
    String workerId,
    DateTime date, {
    required String by,
    String? reason,
  }) async {
    final ref = _refs.attendanceDoc(AttendanceEntry.docIdFor(workerId, date));
    final snap = await getTolerant(ref);
    if (!snap.exists) return;

    final previous = AttendanceEntry.fromMap(dataOf(snap));
    final batch = _refs.db.batch();
    batch.delete(ref);
    batch.set(
      _refs.attendanceLog.doc(),
      _logMap(
        workerId: workerId,
        dateKey: dateKeyOf(date),
        oldStatus: previous.status,
        // The model's `newStatus` is non-nullable, so a clear records the
        // status it removed and is distinguished by `action`.
        newStatus: previous.status,
        changedBy: by,
        reason: reason,
        action: actionClear,
      ),
    );
    await batch.commit();
  }

  @override
  Stream<List<AttendanceLog>> watchLogs({String? workerId, String? dateKey}) {
    Query<Map<String, dynamic>> query = _refs.attendanceLog;
    if (workerId != null) {
      query = query.where('workerId', isEqualTo: workerId);
    }
    if (dateKey != null) {
      query = query.where('dateKey', isEqualTo: dateKey);
    }
    return query
        .orderBy('changedAt', descending: true)
        .limit(500)
        .snapshotsResilient()
        .map((snap) => snap.docs
            .map((d) => AttendanceLog.fromMap(d.id, d.data()))
            .toList(growable: false));
  }

  Map<String, Object?> _logMap({
    required String workerId,
    required String dateKey,
    required AttendanceStatus? oldStatus,
    required AttendanceStatus newStatus,
    required String changedBy,
    required String action,
    String? reason,
  }) =>
      toFirestore({
        ...AttendanceLog(
          id: '',
          workerId: workerId,
          dateKey: dateKey,
          oldStatus: oldStatus,
          newStatus: newStatus,
          changedBy: changedBy,
          // Overwritten below; the server clock is authoritative for audit.
          changedAt: DateTime.fromMillisecondsSinceEpoch(0),
          reason: reason,
        ).toMap(),
        'changedAt': serverNow(),
        'action': action,
      });
}
