import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  Future<String> createBill({
    required String partyId,
    required DateTime date,
    required List<BillLineItem> lineItems,
    double? discount,
    String? gstin,
    double? taxAmount,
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
              taxAmount: taxAmount,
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
