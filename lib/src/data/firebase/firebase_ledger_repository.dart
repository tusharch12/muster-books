import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../models/bill.dart';
import '../../models/ledger.dart';
import '../../models/worker.dart';
import '../../repositories/repositories.dart';
import 'firestore_codec.dart';
import 'firestore_refs.dart';
import 'resilient_snapshots.dart';

/// Firestore [LedgerRepository] - worker advances today, supplier accounts
/// later, discriminated by [LedgerPartyType].
///
/// ### The balance is never typed in
///
/// `LedgerParty.balance` is a cache of `sum(entry.signedAmount)`, and nothing
/// in this class lets a caller set it directly. [addEntry] and [deleteEntry]
/// both run inside `runTransaction` and move the balance only by
/// `FieldValue.increment(±signedAmount)` in the *same* atomic unit as the
/// entry write. A balance that disagrees with its own history is therefore not
/// a state this API can produce. [recomputeBalance] exists purely as a
/// reconciliation tool for data written before this layer existed.
///
/// ### Online requirement
///
/// Unlike attendance, these two methods use a real transaction and so need
/// connectivity: `runTransaction` cannot be queued offline. That is the right
/// trade here - attendance is marked in the yard, whereas advances and bills
/// are entered in the office, and a silently wrong balance is worse than a
/// deferred one. Reads (`watchParties`, `getEntries`) stay fully offline from
/// the local cache.
class FirebaseLedgerRepository implements LedgerRepository {
  FirebaseLedgerRepository(this._refs);

  final FirestoreRefs _refs;

  @override
  Stream<List<LedgerParty>> watchParties(LedgerPartyType type) => _refs.ledgers
      .where('partyType', isEqualTo: type.code)
      .orderBy('name')
      .snapshotsResilient()
      .map((snap) => snap.docs
          .map((d) => LedgerParty.fromMap(d.id, d.data()))
          .toList(growable: false));

  @override
  Future<LedgerParty?> getParty(String id) async {
    final snap = await getTolerant(_refs.ledgerParty(id));
    if (!snap.exists) return null;
    return LedgerParty.fromMap(snap.id, dataOf(snap));
  }

  /// Idempotent: the party id *is* the worker id.
  ///
  /// A deterministic id means a second call cannot create a duplicate account,
  /// and the write is conditional on absence so an existing account's balance
  /// is never reset to zero by the act of "ensuring" it.
  @override
  Future<String> ensureWorkerParty(Worker worker) async {
    final partyId = worker.id;
    final ref = _refs.ledgerParty(partyId);
    final snap = await getTolerant(ref);

    if (!snap.exists) {
      await ref.set(
        toFirestore({
          ...LedgerParty(
            id: partyId,
            partyType: LedgerPartyType.worker,
            name: worker.name,
            linkedWorkerId: worker.id,
          ).toMap(),
          'updatedAt': serverNow(),
        }),
      );
      return partyId;
    }

    // Keep the display name in step with the worker record, nothing else.
    final existing = LedgerParty.fromMap(snap.id, dataOf(snap));
    if (existing.name != worker.name) {
      await ref.set(
        toFirestore({'name': worker.name, 'updatedAt': serverNow()}),
        SetOptions(merge: true),
      );
    }
    return partyId;
  }

  /// Creates a party with a zero balance regardless of what was passed in -
  /// an opening balance is an opening *entry*, not a typed-in number.
  @override
  Future<String> addParty(LedgerParty party) async {
    final partyId =
        party.id.isNotEmpty ? party.id : _refs.newId(_refs.ledgers);
    await _refs.ledgerParty(partyId).set(
          toFirestore({
            ...LedgerParty(
              id: partyId,
              partyType: party.partyType,
              name: party.name,
              linkedWorkerId: party.linkedWorkerId,
            ).toMap(),
            'updatedAt': serverNow(),
          }),
        );
    return partyId;
  }

  Query<Map<String, dynamic>> _entryQuery(
    String partyId, {
    DateTime? from,
    DateTime? to,
  }) {
    Query<Map<String, dynamic>> query = _refs.ledgerEntries(partyId);
    if (from != null) {
      query = query.where('date', isGreaterThanOrEqualTo: ts(dateOnly(from)));
    }
    if (to != null) {
      query = query.where('date', isLessThanOrEqualTo: ts(dateOnly(to)));
    }
    return query.orderBy('date', descending: true);
  }

  @override
  Stream<List<LedgerEntry>> watchEntries(
    String partyId, {
    DateTime? from,
    DateTime? to,
  }) =>
      _entryQuery(partyId, from: from, to: to)
          .snapshotsResilient()
          .map(_toEntries);

  @override
  Future<List<LedgerEntry>> getEntries(
    String partyId, {
    DateTime? from,
    DateTime? to,
  }) async =>
      _toEntries(
        await queryTolerant(_entryQuery(partyId, from: from, to: to)),
      );

  List<LedgerEntry> _toEntries(QuerySnapshot<Map<String, dynamic>> snap) =>
      snap.docs
          .map((d) => LedgerEntry.fromMap(d.id, d.data()))
          .toList(growable: false);

  /// Appends an entry and moves the party balance atomically with it.
  @override
  Future<void> addEntry(LedgerEntry entry) async {
    final partyRef = _refs.ledgerParty(entry.partyId);
    final entryId = entry.id.isNotEmpty
        ? entry.id
        : _refs.newId(_refs.ledgerEntries(entry.partyId));
    final entryRef = _refs.ledgerEntries(entry.partyId).doc(entryId);

    await _refs.db.runTransaction((tx) async {
      final party = await tx.get(partyRef);
      if (!party.exists) {
        throw StateError(
          'Ledger party ${entry.partyId} does not exist. Call '
          'ensureWorkerParty or addParty before adding entries - an entry '
          'with no account would never be reflected in any balance.',
        );
      }
      final existing = await tx.get(entryRef);
      if (existing.exists) {
        throw StateError(
          'Ledger entry $entryId already exists on party ${entry.partyId}. '
          'Entries are append-only; correct one with an opposing entry.',
        );
      }

      tx.set(
        entryRef,
        toFirestore({
          ...entry.toMap(),
          'date': dateOnly(entry.date),
          'createdAt': serverNow(),
        }),
      );
      tx.update(
        partyRef,
        toFirestore({
          'balance': FieldValue.increment(entry.signedAmount),
          'updatedAt': serverNow(),
        }),
      );
    });
  }

  /// Removes an entry and backs its effect out of the balance atomically.
  ///
  /// Refuses a bill-backed entry (`refType == 'bill'`) outright - see the
  /// doc comment on [LedgerRepository.deleteEntry]. The security rules must
  /// enforce the same refusal server-side; this check alone is only a
  /// client-side guard.
  @override
  Future<void> deleteEntry(String partyId, String entryId) async {
    final partyRef = _refs.ledgerParty(partyId);
    final entryRef = _refs.ledgerEntries(partyId).doc(entryId);

    await _refs.db.runTransaction((tx) async {
      final entrySnap = await tx.get(entryRef);
      if (!entrySnap.exists) return;
      final entry = LedgerEntry.fromMap(entrySnap.id, dataOf(entrySnap));
      if (entry.refType == 'bill') {
        throw StateError(
          'Entry $entryId backs a bill and cannot be deleted - void the bill '
          'instead.',
        );
      }

      final party = await tx.get(partyRef);
      tx.delete(entryRef);
      if (party.exists) {
        tx.update(
          partyRef,
          toFirestore({
            'balance': FieldValue.increment(-entry.signedAmount),
            'updatedAt': serverNow(),
          }),
        );
      }
    });
  }

  /// Reverses a posted entry without deleting it, and moves the cached
  /// [LedgerParty.balance] by the entry's *inverse* `signedAmount` in the
  /// same transaction - see [LedgerRepository.voidEntry]'s doc comment for
  /// why the inverse-increment approach is safe here specifically: nothing
  /// else touches the balance between an entry being posted and being
  /// voided except [addEntry]/[deleteEntry] above, both of which already
  /// move the balance by the same entry's `signedAmount` in lockstep, so the
  /// cache can never have drifted out from under this increment.
  ///
  /// If the entry backs a [Bill] (`refType == 'bill'`), the linked bill is
  /// voided in this same transaction - see [Bill]'s class doc comment for
  /// why the two must never be allowed to disagree. The bill and its entry
  /// share one document id by convention (see `FirebaseBillRepository`), so
  /// finding it costs one more `tx.get()`, not a query.
  @override
  Future<void> voidEntry(
    String partyId,
    String entryId, {
    required String by,
    required String reason,
  }) async {
    final partyRef = _refs.ledgerParty(partyId);
    final entryRef = _refs.ledgerEntries(partyId).doc(entryId);

    await _refs.db.runTransaction((tx) async {
      final entrySnap = await tx.get(entryRef);
      if (!entrySnap.exists) return;
      final entry = LedgerEntry.fromMap(entrySnap.id, dataOf(entrySnap));
      if (entry.isVoided) return;

      DocumentSnapshot<Map<String, dynamic>>? billSnap;
      if (entry.refType == 'bill' && entry.refId != null) {
        billSnap = await tx.get(_refs.bill(entry.refId!));
      }

      final party = await tx.get(partyRef);

      tx.update(
        entryRef,
        toFirestore({
          'voidedAt': serverNow(),
          'voidedBy': by,
          'voidReason': reason,
        }),
      );
      if (party.exists) {
        tx.update(
          partyRef,
          toFirestore({
            'balance': FieldValue.increment(-entry.signedAmount),
            'updatedAt': serverNow(),
          }),
        );
      }

      if (billSnap != null && billSnap.exists) {
        final bill = Bill.fromMap(billSnap.id, dataOf(billSnap));
        if (!bill.isVoided) {
          tx.update(
            billSnap.reference,
            toFirestore({
              'voidedAt': serverNow(),
              'voidedBy': by,
              'voidReason': reason,
            }),
          );
        }
      }
    });
  }

  /// Rebuilds a party's balance from the full sum of its entries.
  ///
  /// Not part of [LedgerRepository]; this is a repair path for data that
  /// predates this layer, or for the aftermath of a half-applied manual edit
  /// in the Firebase console. Normal operation never needs it, because
  /// [addEntry] and [deleteEntry] keep the cache exact.
  Future<double> recomputeBalance(String partyId) async {
    final snap = await queryTolerant(_refs.ledgerEntries(partyId));
    final total = snap.docs
        .map((d) => LedgerEntry.fromMap(d.id, d.data()))
        .fold<double>(0, (running, e) => running + e.signedAmount);

    await _refs.ledgerParty(partyId).set(
          toFirestore({'balance': total, 'updatedAt': serverNow()}),
          SetOptions(merge: true),
        );
    return total;
  }
}
