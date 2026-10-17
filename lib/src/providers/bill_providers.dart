import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/discount.dart';
import '../core/roles.dart';
import '../models/bill.dart';
import '../models/bill_line_item.dart';
import '../repositories/repositories.dart';
import 'repository_providers.dart';

/// A party's bills, newest-first (see `FakeBillRepository`/
/// `FirebaseBillRepository`, which both sort by `billNumber` descending).
final billsProvider = StreamProvider.family<List<Bill>, String>(
  (ref, partyId) => ref.watch(billRepositoryProvider).watchBills(partyId),
);

/// One bill by id, for the bill-detail view. Read-once rather than a stream:
/// a bill never changes once posted except to be voided, and that happens
/// from the same screen that reads it, which can just re-read afterwards.
final billProvider = FutureProvider.family<Bill?, String>(
  (ref, id) => ref.watch(billRepositoryProvider).getBill(id),
);

/// The business's most recent bills across every party, newest first, voided
/// ones excluded - backs both Home's 5-item glance strip and the full
/// Activity screen, parameterized by how many to pull. See
/// `BillRepository.watchRecentBills`'s own doc comment for the exclusion and
/// ordering rules this is a thin wrapper over.
final recentBillsProvider = StreamProvider.family<List<Bill>, int>(
  (ref, limit) =>
      ref.watch(billRepositoryProvider).watchRecentBills(limit: limit),
);

/// Posts and voids bills.
///
/// Kept separate from [ledgerControllerProvider] in
/// `providers/ledger_providers.dart` for the same reason `BillRepository` is
/// kept separate from `LedgerRepository` - a bill is line items, a number and
/// a lifecycle of its own, even though posting one always drops exactly one
/// `LedgerEntry` as a side effect.
final billControllerProvider = Provider<BillController>(
  (ref) => BillController(ref),
);

class BillController {
  const BillController(this._ref);

  final Ref _ref;

  /// Builds and posts a bill. [billNumber] and [id] are ignored - the
  /// repository claims both - so a caller only ever has to describe what is
  /// being billed.
  ///
  /// Each line item carries its own discount, if any, inside [lineItems]
  /// itself (see `BillLineItem.discount`) - this signature only needs a
  /// separate [discount] for the bill-level one, applied once to the sum of
  /// those already-item-discounted lines (see `Bill`'s class doc comment for
  /// the exact order). [gstPercent] replaces the old reference-only tax
  /// figure: it is the one real rate input GST is now computed from.
  ///
  /// Exactly one of [partyId] or [customerName] must be given: a real
  /// ledger party, or a walk-in sale with no account behind it (see
  /// `Bill.isWalkIn`). The caller - `CreateBillScreen` - enforces this before
  /// calling; nothing here re-checks it, the same way it does not re-check
  /// any other UI-level validation (an empty line list, say).
  Future<String> createBill({
    String? partyId,
    String? customerName,
    String? customerPhone,
    required DateTime date,
    required List<BillLineItem> lineItems,
    Discount? discount,
    String? gstin,
    double? gstPercent,
    String? externalReference,
    String? note,
    required String createdBy,
  }) =>
      _ref.read(billRepositoryProvider).createBill(
            Bill(
              id: '',
              partyId: partyId,
              billNumber: 0,
              date: date,
              lineItems: lineItems,
              discount: discount,
              gstin: gstin,
              gstPercent: gstPercent,
              externalReference: externalReference?.trim().isEmpty == true
                  ? null
                  : externalReference?.trim(),
              customerName: customerName?.trim().isEmpty == true
                  ? null
                  : customerName?.trim(),
              customerPhone: customerPhone?.trim().isEmpty == true
                  ? null
                  : customerPhone?.trim(),
              note: note?.trim().isEmpty == true ? null : note?.trim(),
              createdBy: createdBy,
            ),
          );

  /// **Admin-only** - see [BillRepository.voidBill]'s doc comment. This
  /// controller does not re-check [Role.canVoidLedgerEntries] itself; the
  /// calling screen must already have gated the action from view.
  Future<void> voidBill(
    String id, {
    required String by,
    required String reason,
  }) =>
      _ref.read(billRepositoryProvider).voidBill(id, by: by, reason: reason);
}
