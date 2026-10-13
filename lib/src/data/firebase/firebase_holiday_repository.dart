import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/attendance_cycle.dart';
import '../../models/attendance_entry.dart';
import '../../repositories/repositories.dart';
import 'firestore_codec.dart';
import 'firestore_refs.dart';
import 'resilient_snapshots.dart';

/// Firestore [HolidayRepository].
///
/// The document id is the day key (`2026-10-07`), so declaring the same
/// holiday twice overwrites rather than duplicating - the same trick
/// attendance uses, for the same reason.
class FirebaseHolidayRepository implements HolidayRepository {
  FirebaseHolidayRepository(this._refs);

  final FirestoreRefs _refs;

  Query<Map<String, dynamic>> _rangeQuery(DateTime from, DateTime to) => _refs
      .holidays
      .where('date', isGreaterThanOrEqualTo: ts(dateOnly(from)))
      .where('date', isLessThanOrEqualTo: ts(dateOnly(to)))
      .orderBy('date');

  @override
  Stream<List<Holiday>> watchHolidays({
    required DateTime from,
    required DateTime to,
  }) =>
      _rangeQuery(from, to).snapshotsResilient().map(_toHolidays);

  @override
  Future<List<Holiday>> getHolidays({
    required DateTime from,
    required DateTime to,
  }) async =>
      _toHolidays(await queryTolerant(_rangeQuery(from, to)));

  List<Holiday> _toHolidays(QuerySnapshot<Map<String, dynamic>> snap) =>
      snap.docs
          .map((d) => Holiday.fromMap(d.id, d.data()))
          .toList(growable: false);

  @override
  Future<void> upsertHoliday(Holiday holiday) => _refs
      .holiday(holiday.id)
      .set(toFirestore({...holiday.toMap(), 'date': dateOnly(holiday.date)}));

  @override
  Future<void> deleteHoliday(DateTime date) =>
      _refs.holiday(dateKeyOf(date)).delete();
}
