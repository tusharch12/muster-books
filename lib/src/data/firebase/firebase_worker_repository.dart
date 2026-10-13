import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/attendance_cycle.dart';
import '../../models/wage.dart';
import '../../models/worker.dart';
import '../../repositories/repositories.dart';
import 'firestore_codec.dart';
import 'firestore_refs.dart';
import 'resilient_snapshots.dart';

/// Firestore [WorkerRepository].
///
/// Two invariants live here and are worth stating plainly, because payroll
/// correctness rests on them:
///
///  * a worker is **never deleted** - leaving sets `exitDate` and `archived`,
///    which keeps every past cycle's attendance and payroll intact;
///  * wages are **append-only** - a raise closes the old rate and inserts a
///    new one, so a rate change made today cannot rewrite last cycle's pay.
class FirebaseWorkerRepository implements WorkerRepository {
  FirebaseWorkerRepository(this._refs);

  final FirestoreRefs _refs;

  Query<Map<String, dynamic>> _workerQuery({required bool includeArchived}) {
    Query<Map<String, dynamic>> query = _refs.workers;
    if (!includeArchived) {
      query = query.where('archived', isEqualTo: false);
    }
    return query.orderBy('name');
  }

  @override
  Stream<List<Worker>> watchWorkers({bool includeArchived = false}) =>
      _workerQuery(includeArchived: includeArchived)
          .snapshotsResilient()
          .map(_toWorkers);

  @override
  Future<List<Worker>> getWorkers({bool includeArchived = false}) async {
    final snap = await queryTolerant(
      _workerQuery(includeArchived: includeArchived),
    );
    return _toWorkers(snap);
  }

  List<Worker> _toWorkers(QuerySnapshot<Map<String, dynamic>> snap) => snap.docs
      .map((d) => Worker.fromMap(d.id, d.data()))
      .toList(growable: false);

  @override
  Future<Worker?> getWorker(String id) async {
    final snap = await getTolerant(_refs.worker(id));
    if (!snap.exists) return null;
    return Worker.fromMap(snap.id, dataOf(snap));
  }

  /// Creates the worker and their opening wage in one batch.
  ///
  /// Batched rather than two awaits so a worker can never land in Firestore
  /// without a rate - a worker with no wage would silently compute to zero pay
  /// at the end of the cycle.
  @override
  Future<String> addWorker(Worker worker, {required Wage openingWage}) async {
    final workerId =
        worker.id.isNotEmpty ? worker.id : _refs.newId(_refs.workers);
    final workerRef = _refs.worker(workerId);

    final wageId = openingWage.id.isNotEmpty
        ? openingWage.id
        : _refs.newId(_refs.wages(workerId));

    final batch = _refs.db.batch();
    batch.set(
      workerRef,
      toFirestore({
        ...worker.toMap(),
        'createdAt': serverNow(),
        'updatedAt': serverNow(),
      }),
    );
    batch.set(
      _refs.wages(workerId).doc(wageId),
      toFirestore(openingWage.toMap()),
    );
    await batch.commit();
    return workerId;
  }

  /// Merges the editable fields of a worker.
  ///
  /// `merge: true` with `createdAt` dropped: a round-trip through the edit
  /// screen must not blank out the creation stamp, and must not resurrect a
  /// field the server has since changed.
  @override
  Future<void> updateWorker(Worker worker) async {
    final map = {...worker.toMap()}
      ..remove('createdAt')
      ..['updatedAt'] = serverNow();
    await _refs.worker(worker.id).set(toFirestore(map), SetOptions(merge: true));
  }

  /// Archives rather than deletes. See the class comment.
  @override
  Future<void> archiveWorker(String id, {required DateTime exitDate}) async {
    await _refs.worker(id).set(
          toFirestore({
            'exitDate': dateOnly(exitDate),
            'archived': true,
            'updatedAt': serverNow(),
          }),
          SetOptions(merge: true),
        );
  }

  @override
  Future<List<Worker>> findByPhone(String phone) async {
    final trimmed = phone.trim();
    if (trimmed.isEmpty) return const [];
    final snap = await queryTolerant(
      _refs.workers.where('phone', isEqualTo: trimmed),
    );
    return _toWorkers(snap);
  }

  Query<Map<String, dynamic>> _wageQuery(String workerId) =>
      _refs.wages(workerId).orderBy('effectiveFrom', descending: true);

  @override
  Stream<List<Wage>> watchWages(String workerId) =>
      _wageQuery(workerId).snapshotsResilient().map(_toWages);

  @override
  Future<List<Wage>> getWages(String workerId) async {
    final snap = await queryTolerant(_wageQuery(workerId));
    return _toWages(snap);
  }

  List<Wage> _toWages(QuerySnapshot<Map<String, dynamic>> snap) => snap.docs
      .map((d) => Wage.fromMap(d.id, d.data()))
      .toList(growable: false);

  /// Appends a rate and closes the previous one - in a single batch.
  ///
  /// The close is written as an `effectiveTo`-only field update, never a whole
  /// document `set`, so there is no code path here that can touch a past
  /// rate's `amount`. The security rules enforce the same thing server-side
  /// (see `firestore.rules`): a wage update that changes `amount`,
  /// `effectiveFrom` or `wageType` is rejected.
  ///
  /// Throws if [wage] would start on or before an already-open rate's start
  /// date. Correcting a mistyped amount is a forward-dated new rate, not an
  /// in-place edit - otherwise a cycle already paid out would change value.
  @override
  Future<void> addWage(String workerId, Wage wage) async {
    final from = dateOnly(wage.effectiveFrom);
    final closeAt = DateTime(from.year, from.month, from.day - 1);

    final existing = await queryTolerant(_refs.wages(workerId));
    final batch = _refs.db.batch();

    for (final doc in existing.docs) {
      final prev = Wage.fromMap(doc.id, doc.data());
      final prevFrom = dateOnly(prev.effectiveFrom);

      if (!prevFrom.isBefore(from)) {
        throw StateError(
          'A wage effective ${dateKeyOf(prevFrom)} already exists for worker '
          '$workerId. A new rate must start after it - past rates are '
          'append-only so settled payroll cannot change value.',
        );
      }

      // Close anything still open, or whose window runs past the new start.
      final overlaps = prev.effectiveTo == null ||
          !dateOnly(prev.effectiveTo!).isBefore(from);
      if (overlaps) {
        batch.update(doc.reference, toFirestore({'effectiveTo': closeAt}));
      }
    }

    final wageId =
        wage.id.isNotEmpty ? wage.id : _refs.newId(_refs.wages(workerId));
    batch.set(_refs.wages(workerId).doc(wageId), toFirestore(wage.toMap()));

    await batch.commit();
  }

  /// The rate covering [date].
  ///
  /// Ordered newest-first and filtered by `Wage.coversDate`, so a closed
  /// window is respected and the most recent applicable rate wins.
  @override
  Future<Wage?> wageOn(String workerId, DateTime date) async {
    final day = dateOnly(date);
    final snap = await queryTolerant(
      _refs
          .wages(workerId)
          .where('effectiveFrom', isLessThanOrEqualTo: ts(day))
          .orderBy('effectiveFrom', descending: true),
    );
    for (final doc in snap.docs) {
      final wage = Wage.fromMap(doc.id, doc.data());
      if (wage.coversDate(day)) return wage;
    }
    return null;
  }
}
