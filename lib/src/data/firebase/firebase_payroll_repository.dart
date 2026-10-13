import '../../models/payroll_result.dart';
import '../../repositories/repositories.dart';
import 'firestore_codec.dart';
import 'firestore_refs.dart';
import 'resilient_snapshots.dart';

/// Firestore [PayrollRepository].
///
/// ### What "locked" means
///
/// A [PayrollResult] with `lockedAt` set is a paid-out cycle. The rest of the
/// app treats it as read-only: attendance for that cycle stops being editable
/// and the figures stop being recomputed. So the lock is not a UI flag, it is
/// the record that money changed hands.
///
/// Unlocking is therefore an audited admin override, not an undo. [unlock]
/// refuses to run without a reason and writes a `payroll_audit` document
/// before anything becomes editable again. `firestore.rules` backs this up:
/// a document with `lockedAt` set can only be updated by a write that both
/// clears `lockedAt` and carries a non-empty `unlockReason`.
class FirebasePayrollRepository implements PayrollRepository {
  FirebasePayrollRepository(this._refs);

  final FirestoreRefs _refs;

  static String payrollIdFor(String workerId, String cycleKey) =>
      '${workerId}_$cycleKey';

  @override
  Future<PayrollResult?> getSaved(String workerId, String cycleKey) async {
    final snap =
        await getTolerant(_refs.payroll(payrollIdFor(workerId, cycleKey)));
    if (!snap.exists) return null;
    return PayrollResult.fromMap(dataOf(snap));
  }

  @override
  Stream<List<PayrollResult>> watchCycle(String cycleKey) => _refs.payrolls
      .where('cycleKey', isEqualTo: cycleKey)
      .orderBy('workerId')
      .snapshotsResilient()
      .map((snap) => snap.docs
          .map((d) => PayrollResult.fromMap(d.data()))
          .toList(growable: false));

  @override
  Future<bool> isLocked(String workerId, String cycleKey) async {
    final saved = await getSaved(workerId, cycleKey);
    return saved?.isLocked ?? false;
  }

  /// Freezes the cycle.
  ///
  /// Refuses to re-lock an already-locked cycle. Silently overwriting a frozen
  /// result would change a figure someone has already been paid against, which
  /// is the exact failure the lock exists to prevent - [unlock] is the only
  /// way back, and it leaves a trail.
  ///
  /// `lockedAt` is a server timestamp, not the device clock: a phone with a
  /// wrong date must not be able to backdate when a payout was frozen.
  @override
  Future<void> lock(PayrollResult result, {required String by}) async {
    final ref = _refs.payroll(result.id);
    final existing = await getTolerant(ref);
    if (existing.exists && PayrollResult.fromMap(dataOf(existing)).isLocked) {
      throw StateError(
        'Payroll ${result.id} is already locked. Unlock it with a reason '
        'before writing a new result.',
      );
    }

    await ref.set(
      toFirestore({
        ...result.toMap(),
        'lockedAt': serverNow(),
        'lockedBy': by,
      }),
    );
  }

  /// Audited admin override. Requires a reason.
  @override
  Future<void> unlock(
    String workerId,
    String cycleKey, {
    required String by,
    required String reason,
  }) async {
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        reason,
        'reason',
        'Unlocking a paid cycle is an audited override - a reason is required.',
      );
    }

    final payrollId = payrollIdFor(workerId, cycleKey);
    final ref = _refs.payroll(payrollId);
    final snap = await getTolerant(ref);
    if (!snap.exists) {
      throw StateError('No payroll $payrollId to unlock.');
    }
    final current = PayrollResult.fromMap(dataOf(snap));
    if (!current.isLocked) return;

    // One batch, so the audit record cannot exist without the unlock, and the
    // unlock cannot happen without the audit record.
    final batch = _refs.db.batch();
    batch.update(
      ref,
      toFirestore({
        'lockedAt': null,
        'lockedBy': null,
        'unlockedAt': serverNow(),
        'unlockedBy': by,
        'unlockReason': trimmed,
        'unlockCount': _priorUnlockCount(dataOf(snap)) + 1,
      }),
    );
    batch.set(
      _refs.payrollAudit.doc(),
      toFirestore({
        'action': 'payroll_unlock',
        'payrollId': payrollId,
        'workerId': workerId,
        'cycleKey': cycleKey,
        'previousLockedAt': current.lockedAt,
        'previousLockedBy': current.lockedBy,
        'netPayAtUnlock': current.netPay,
        'changedBy': by,
        'changedAt': serverNow(),
        'reason': trimmed,
      }),
    );
    await batch.commit();
  }

  int _priorUnlockCount(Map<String, Object?> data) {
    final raw = data['unlockCount'];
    return raw is num ? raw.toInt() : 0;
  }
}
