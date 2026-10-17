import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../models/bill.dart';
import '../../models/ledger.dart';
import '../../repositories/repositories.dart';
import 'firestore_codec.dart';
import 'firestore_refs.dart';
import 'resilient_snapshots.dart';

/// Firestore [BillRepository] - sales invoices to a customer, purchase bills
/// recorded from a supplier, one engine either way (see [Bill]'s class doc
/// comment).
///
/// ### Bill numbering is concurrency-safe, by construction
///
/// [createBill] claims [Bill.billNumber] from the single counter document at
/// [FirestoreRefs.billNumberCounter], read and incremented inside a real
/// `runTransaction` - **not** a `WriteBatch`. A batch has no read step: two
/// devices racing a batched write could both read the counter as, say, `336`
/// moments apart and both write `337`, because neither write ever looked at
/// what the other was about to do. A transaction is different - Firestore
/// re-runs the whole callback if the documents it read changed underneath it
/// before it committed, so the *second* device's transaction is retried,
/// re-reads the counter (now `337`), and correctly claims `338`. That retry
/// is exactly the concurrency safety [Bill.billNumber]'s doc comment asks
/// for, and it is the one thing a batch structurally cannot provide.
///
/// ### The bill and its ledger entry share one id
///
/// [createBill] posts the bill's backing [LedgerEntry] at
/// `ledgers/{partyId}/entries/{billId}` - the *same* id as the bill
/// document, not Firestore's own autoid. [voidBill] (and
/// `FirebaseLedgerRepository.voidEntry`, voiding from the other direction)
/// both rely on this: a transaction's `get()` can only address a document
/// reference, never run a query, so without a shared id, finding "the entry
/// this bill posted" would need either a stored `entryId` field on [Bill]
/// (which the contract does not carry) or a query outside the transaction
/// (which would reopen the exact race the transaction exists to close).
class FirebaseBillRepository implements BillRepository {
  FirebaseBillRepository(this._refs);

  final FirestoreRefs _refs;

  Query<Map<String, dynamic>> _billsQuery(String partyId) => _refs.bills
      .where('partyId', isEqualTo: partyId)
      .orderBy('billNumber', descending: true);

  @override
  Stream<List<Bill>> watchBills(String partyId) =>
      _billsQuery(partyId).snapshotsResilient().map(_toBills);

  @override
  Future<List<Bill>> getBills(String partyId) async =>
      _toBills(await queryTolerant(_billsQuery(partyId)));

  List<Bill> _toBills(QuerySnapshot<Map<String, dynamic>> snap) => snap.docs
      .map((d) => Bill.fromMap(d.id, d.data()))
      .toList(growable: false);

  @override
  Future<Bill?> getBill(String id) async {
    final snap = await getTolerant(_refs.bill(id));
    if (!snap.exists) return null;
    return Bill.fromMap(snap.id, dataOf(snap));
  }

  /// Creates [bill], claims its [Bill.billNumber], and - unless
  /// [Bill.isWalkIn] - posts its one backing [LedgerEntry], all inside one
  /// [runTransaction]. See this class's doc comment for why the counter
  /// read-then-increment specifically needs a transaction rather than a
  /// batch; see `Bill.isWalkIn`'s doc comment for why a walk-in bill skips
  /// the party lookup and the ledger entry entirely - it has no account to
  /// validate against or post a balance change to.
  @override
  Future<String> createBill(Bill bill) async {
    final billId = _refs.newId(_refs.bills);
    final billRef = _refs.bill(billId);
    final counterRef = _refs.billNumberCounter;

    if (bill.partyId == null) {
      await _refs.db.runTransaction((tx) async {
        final counterSnap = await tx.get(counterRef);
        final current = counterSnap.exists
            ? ((counterSnap.data()?['value'] as num?)?.toInt() ?? 0)
            : 0;
        final billNumber = current + 1;

        final created = Bill(
          id: billId,
          billNumber: billNumber,
          date: dateOnly(bill.date),
          lineItems: bill.lineItems,
          discount: bill.discount,
          gstin: bill.gstin,
          gstPercent: bill.gstPercent,
          customerName: bill.customerName,
          customerPhone: bill.customerPhone,
          note: bill.note,
          createdBy: bill.createdBy,
        );
        _checkNotNegative(created);

        tx.set(counterRef, {'value': billNumber});
        tx.set(
          billRef,
          toFirestore({...created.toMap(), 'createdAt': serverNow()}),
        );
      });
      return billId;
    }

    final partyRef = _refs.ledgerParty(bill.partyId!);
    final entryRef = _refs.ledgerEntries(bill.partyId!).doc(billId);

    await _refs.db.runTransaction((tx) async {
      final partySnap = await tx.get(partyRef);
      if (!partySnap.exists) {
        throw StateError(
          'Ledger party ${bill.partyId} does not exist. Add the party '
          'before billing it.',
        );
      }
      final partyType = LedgerPartyType.fromCode(
        partySnap.data()?['partyType'] as String? ?? 'worker',
      );

      final counterSnap = await tx.get(counterRef);
      final current = counterSnap.exists
          ? ((counterSnap.data()?['value'] as num?)?.toInt() ?? 0)
          : 0;
      final billNumber = current + 1;

      final created = Bill(
        id: billId,
        partyId: bill.partyId,
        billNumber: billNumber,
        date: dateOnly(bill.date),
        lineItems: bill.lineItems,
        discount: bill.discount,
        gstin: bill.gstin,
        gstPercent: bill.gstPercent,
        externalReference: bill.externalReference,
        note: bill.note,
        createdBy: bill.createdBy,
      );
      _checkNotNegative(created);

      final direction = LedgerEntryType.bill.directionFor(partyType);
      final entry = LedgerEntry(
        id: billId,
        partyId: bill.partyId!,
        type: LedgerEntryType.bill,
        amount: created.total,
        direction: direction,
        date: created.date,
        refType: 'bill',
        refId: billId,
      );

      tx.set(counterRef, {'value': billNumber});
      tx.set(
        billRef,
        toFirestore({...created.toMap(), 'createdAt': serverNow()}),
      );
      tx.set(
        entryRef,
        toFirestore({...entry.toMap(), 'createdAt': serverNow()}),
      );
      tx.update(
        partyRef,
        toFirestore({
          'balance': FieldValue.increment(entry.signedAmount),
          'updatedAt': serverNow(),
        }),
      );
    });

    return billId;
  }

  /// A discount larger than what it is applied against makes either a
  /// line's `netAmount` or the bill's `subtotalAfterDiscount` (and so
  /// `total`) negative. Posted verbatim, that would invert the ledger
  /// direction - an over-discounted SALE would read as REDUCING what the
  /// customer owes instead of charging them a smaller amount. Reject rather
  /// than clamp: clamping would silently charge a different figure than
  /// what was typed, with no indication to the person who typed it. Checked
  /// line-by-line first, then at the bill level, so the thrown message can
  /// say *which* discount - an item's or the bill's - is the one that is
  /// too large, rather than only reporting the end result. Shared by both
  /// branches of [createBill] - see the identical guard and its reasoning in
  /// `FakeBillRepository.createBill` (fake_repositories.dart).
  void _checkNotNegative(Bill created) {
    for (final line in created.lineItems) {
      if (line.netAmount < 0) {
        throw StateError(
          'Line "${line.description}"\'s own discount '
          '(₹${line.discount?.amountOff(line.grossAmount)}) exceeds that '
          'line\'s amount (₹${line.grossAmount}). Reduce this line\'s '
          'discount before posting.',
        );
      }
    }
    if (created.subtotalAfterDiscount < 0) {
      throw StateError(
        'The bill discount (₹${created.discount?.amountOff(created.itemSubtotal)}) '
        'exceeds the item subtotal (₹${created.itemSubtotal}). Reduce the '
        'bill discount before posting.',
      );
    }
    if (created.total < 0) {
      throw StateError(
        'This bill\'s total (₹${created.total}) is negative. Reduce the '
        'discount or GST before posting.',
      );
    }
  }

  /// Voids [id] and its linked [LedgerEntry] together, reversing the
  /// balance effect in the same transaction - see
  /// [LedgerRepository.voidEntry]'s doc comment for why an inverse
  /// `FieldValue.increment` is safe here, and [Bill]'s class doc comment for
  /// why the bill and its entry must never be allowed to disagree on
  /// voided-ness. A walk-in bill ([Bill.isWalkIn]) has neither - voiding one
  /// only ever marks the bill document itself.
  @override
  Future<void> voidBill(
    String id, {
    required String by,
    required String reason,
  }) async {
    final billRef = _refs.bill(id);

    await _refs.db.runTransaction((tx) async {
      final billSnap = await tx.get(billRef);
      if (!billSnap.exists) return;
      final bill = Bill.fromMap(billSnap.id, dataOf(billSnap));
      if (bill.isVoided) return;

      if (bill.partyId == null) {
        tx.update(
          billRef,
          toFirestore({
            'voidedAt': serverNow(),
            'voidedBy': by,
            'voidReason': reason,
          }),
        );
        return;
      }

      final partyRef = _refs.ledgerParty(bill.partyId!);
      final entryRef = _refs.ledgerEntries(bill.partyId!).doc(id);
      final entrySnap = await tx.get(entryRef);
      final partySnap = await tx.get(partyRef);

      tx.update(
        billRef,
        toFirestore({
          'voidedAt': serverNow(),
          'voidedBy': by,
          'voidReason': reason,
        }),
      );

      if (entrySnap.exists) {
        final entry = LedgerEntry.fromMap(entrySnap.id, dataOf(entrySnap));
        if (!entry.isVoided) {
          tx.update(
            entryRef,
            toFirestore({
              'voidedAt': serverNow(),
              'voidedBy': by,
              'voidReason': reason,
            }),
          );
          if (partySnap.exists) {
            tx.update(
              partyRef,
              toFirestore({
                'balance': FieldValue.increment(-entry.signedAmount),
                'updatedAt': serverNow(),
              }),
            );
          }
        }
      }
    });
  }

  /// See [BillRepository.watchRecentBills]'s doc comment. [Bill.billNumber]
  /// is one global per-business counter (claimed inside [createBill]'s
  /// transaction, never per-party), so ordering by it descending is already
  /// newest-first across every party - no extra `date` index needed just for
  /// this glance list. Voided bills are filtered client-side after the
  /// query, the same way [_toBills]'s callers already do, rather than with a
  /// `voidedAt` field filter - there is no existing index or convention in
  /// this codebase for querying on that field, and this list is small enough
  /// that fetching a few extra and dropping voided ones costs nothing.
  @override
  Stream<List<Bill>> watchRecentBills({int limit = 5}) => _refs.bills
      .orderBy('billNumber', descending: true)
      .limit(limit)
      .snapshotsResilient()
      .map((snap) => _toBills(snap).where((b) => !b.isVoided).toList(growable: false));
}
