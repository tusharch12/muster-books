import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/attendance_cycle.dart';
import '../core/enums.dart';
import '../models/ledger.dart';
import 'repository_providers.dart';

final ledgerPartiesProvider =
    StreamProvider.family<List<LedgerParty>, LedgerPartyType>(
  (ref, type) => ref.watch(ledgerRepositoryProvider).watchParties(type),
);

/// A party by id, whichever type it is. Lets the ledger screen be opened from
/// a deep link with nothing but an id.
final ledgerPartyProvider = Provider.family<LedgerParty?, String>((ref, id) {
  for (final type in LedgerPartyType.values) {
    final list = ref.watch(ledgerPartiesProvider(type)).valueOrNull;
    final hit = list?.firstWhereOrNull((p) => p.id == id);
    if (hit != null) return hit;
  }
  return null;
});

final ledgerEntriesProvider =
    StreamProvider.family<List<LedgerEntry>, String>(
  (ref, partyId) => ref.watch(ledgerRepositoryProvider).watchEntries(partyId),
);

/// One line of the running statement.
@immutable
class StatementLine {
  const StatementLine({required this.entry, required this.balanceAfter});

  final LedgerEntry entry;
  final double balanceAfter;
}

@immutable
class Statement {
  const Statement({
    required this.lines,
    required this.closingBalance,
    required this.totalDebits,
    required this.totalCredits,
  });

  final List<StatementLine> lines;
  final double closingBalance;
  final double totalDebits;
  final double totalCredits;

  bool get isEmpty => lines.isEmpty;
}

/// Entries oldest-first with a running balance down the side - the shape of a
/// paper ledger, which is what the owner is used to checking against.
final statementProvider = Provider.family<Statement, String>((ref, partyId) {
  final entries = ref.watch(ledgerEntriesProvider(partyId)).valueOrNull ??
      const <LedgerEntry>[];
  final sorted = [...entries]..sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

  var running = 0.0;
  var debits = 0.0;
  var credits = 0.0;
  final lines = <StatementLine>[];
  for (final e in sorted) {
    running += e.signedAmount;
    if (e.direction == LedgerDirection.debit) {
      debits += e.amount;
    } else {
      credits += e.amount;
    }
    lines.add(StatementLine(entry: e, balanceAfter: running));
  }

  return Statement(
    lines: lines,
    closingBalance: running,
    totalDebits: debits,
    totalCredits: credits,
  );
});

final ledgerControllerProvider = Provider<LedgerController>(
  (ref) => LedgerController(ref),
);

class LedgerController {
  const LedgerController(this._ref);

  final Ref _ref;

  /// [partyType] is required because direction is not a property of the
  /// entry type alone - paying a worker and paying a supplier move the
  /// balance opposite ways. See [LedgerEntryType.directionFor].
  Future<void> addEntry({
    required String partyId,
    required LedgerPartyType partyType,
    required LedgerEntryType type,
    required double amount,
    required DateTime date,
    LedgerDirection? direction,
    String? note,
    PaymentMode? paymentMode,
  }) =>
      _ref.read(ledgerRepositoryProvider).addEntry(
            LedgerEntry(
              id: '',
              partyId: partyId,
              type: type,
              amount: amount,
              direction: direction ?? type.directionFor(partyType),
              date: dateOnly(date),
              note: note?.trim().isEmpty == true ? null : note?.trim(),
              paymentMode: paymentMode,
            ),
          );

  Future<void> deleteEntry(String partyId, String entryId) =>
      _ref.read(ledgerRepositoryProvider).deleteEntry(partyId, entryId);

  /// Reverses a posted entry. **Admin-only** - see
  /// [LedgerRepository.voidEntry]'s doc comment; this controller does not
  /// re-check [Role.canVoidLedgerEntries] itself, the same way [deleteEntry]
  /// above does not re-check [Role.canRecordLedgerEntries] - the caller
  /// (a screen) must already have gated the action from view, per this
  /// app's "a normal user must not see this option at all" rule.
  Future<void> voidEntry(
    String partyId,
    String entryId, {
    required String by,
    required String reason,
  }) =>
      _ref
          .read(ledgerRepositoryProvider)
          .voidEntry(partyId, entryId, by: by, reason: reason);

  Future<String> addSupplier(String name, {String? phone, String? address}) =>
      addParty(
        type: LedgerPartyType.supplier,
        name: name,
        phone: phone,
        address: address,
      );

  Future<String> addCustomer(String name, {String? phone, String? address}) =>
      addParty(
        type: LedgerPartyType.customer,
        name: name,
        phone: phone,
        address: address,
      );

  Future<String> addParty({
    required LedgerPartyType type,
    required String name,
    String? phone,
    String? address,
  }) =>
      _ref.read(ledgerRepositoryProvider).addParty(
            LedgerParty(
              id: '',
              partyType: type,
              name: name.trim(),
              phone: (phone ?? '').trim().isEmpty ? null : phone!.trim(),
              address:
                  (address ?? '').trim().isEmpty ? null : address!.trim(),
              updatedAt: DateTime.now(),
            ),
          );
}

/// Every piece of party-type-specific wording in one place.
///
/// The ledger screen reads only from here, so turning it into the supplier
/// accounts screen is a change of [LedgerPartyType] and nothing else.
///
/// Every label below is its own exhaustive switch on [partyType] with no
/// `default` and no shortcut through a boolean. That is deliberate: a single
/// `isWorker` bool reads correctly for the two party types that exist today,
/// but a third one would silently fall into the `else` branch and show
/// supplier wording on an account that isn't a supplier - compiling cleanly
/// and failing only on screen. Keeping [isWorker] as a convenience is fine
/// (callers outside this class use it to choose between two known branches
/// of their own), but nothing in this class may use it to decide a label.
@immutable
class LedgerVocabulary {
  const LedgerVocabulary(this.partyType);

  final LedgerPartyType partyType;

  bool get isWorker => partyType == LedgerPartyType.worker;

  String get partyNoun => switch (partyType) {
        LedgerPartyType.worker => 'worker',
        LedgerPartyType.supplier => 'supplier',
        LedgerPartyType.customer => 'customer',
      };

  String get partyNounCapital => switch (partyType) {
        LedgerPartyType.worker => 'Worker',
        LedgerPartyType.supplier => 'Supplier',
        LedgerPartyType.customer => 'Customer',
      };

  String get listTitle => switch (partyType) {
        LedgerPartyType.worker => 'Worker ledger',
        LedgerPartyType.supplier => 'Supplier accounts',
        LedgerPartyType.customer => 'Customer accounts',
      };

  String get accountsTitle => switch (partyType) {
        LedgerPartyType.worker => 'Worker accounts',
        LedgerPartyType.supplier => 'Supplier accounts',
        LedgerPartyType.customer => 'Customer accounts',
      };

  String get emptyTitle => switch (partyType) {
        LedgerPartyType.worker => 'No worker accounts yet',
        LedgerPartyType.supplier => 'No suppliers yet',
        LedgerPartyType.customer => 'No customers yet',
      };

  String get emptyMessage => switch (partyType) {
        LedgerPartyType.worker =>
          'Add a worker and their advance account appears here automatically.',
        LedgerPartyType.supplier =>
          'Add a supplier to start recording bills and payments.',
        LedgerPartyType.customer =>
          'Add a customer to start billing and recording payments.',
      };

  String get entriesEmptyTitle => 'Nothing recorded yet';

  String get entriesEmptyMessage => switch (partyType) {
        LedgerPartyType.worker =>
          'Advances, fines and payments you record will show here with a running balance.',
        LedgerPartyType.supplier =>
          'Bills and payments you record will show here with a running balance.',
        LedgerPartyType.customer =>
          'Bills and payments you record will show here with a running balance.',
      };

  /// The sign convention is the same for every party type; only the sentence
  /// changes. Used on a single account's statement header - see [totalLabel]
  /// for the dashboard-level "Total receivable"/"Total payable" hero figure.
  String balanceLabel(double balance) {
    if (balance.abs() < 0.5) return 'Account settled';
    return switch (partyType) {
      LedgerPartyType.worker =>
        balance > 0 ? 'Taken from you' : 'You owe this worker',
      LedgerPartyType.supplier =>
        balance > 0 ? 'Paid in advance' : 'You owe this supplier',
      LedgerPartyType.customer =>
        balance > 0 ? 'Owes you' : 'Paid in advance',
    };
  }

  /// The dashboard summary banner shown above the supplier/customer party
  /// list - what the business is owed, or owes, across every account of this
  /// type. Not used for [LedgerPartyType.worker]: there is no single "total"
  /// figure an owner checks across every worker's advance account the way
  /// they check what one supplier or one customer owes.
  String get totalLabel => switch (partyType) {
        LedgerPartyType.worker => 'Total outstanding',
        LedgerPartyType.supplier => 'Total payable',
        LedgerPartyType.customer => 'Total receivable',
      };

  String get addEntryTitle => switch (partyType) {
        LedgerPartyType.worker => 'Add entry',
        LedgerPartyType.supplier => 'Add bill or payment',
        LedgerPartyType.customer => 'Add bill or payment',
      };

  String get debitLabel => switch (partyType) {
        LedgerPartyType.worker => 'Increases what they owe',
        LedgerPartyType.supplier => 'Reduces what you owe',
        LedgerPartyType.customer => 'Increases what they owe',
      };

  String get creditLabel => switch (partyType) {
        LedgerPartyType.worker => 'Reduces what they owe',
        LedgerPartyType.supplier => 'Increases what you owe',
        LedgerPartyType.customer => 'Reduces what they owe',
      };

  /// Wording for the "Bill" entry type as it appears in this party's own
  /// context - a sales invoice raised on a customer reads differently from a
  /// purchase bill recorded from a supplier, even though both are
  /// `LedgerEntryType.bill` under the hood (see `directionFor`'s doc
  /// comment). Falls back to [LedgerEntryType.bill]'s own label for workers,
  /// where this entry type is unreachable anyway.
  String get billLabel => switch (partyType) {
        LedgerPartyType.worker => LedgerEntryType.bill.label,
        LedgerPartyType.supplier => 'Bill received',
        LedgerPartyType.customer => 'Sales bill',
      };

  /// Tab/section label for the payment-type entries on this party - "Deposits"
  /// reads oddly for a customer who is paying down an invoice, so this is
  /// "Payments" there, while "Deposits" fits a supplier's advance-payment
  /// habit better. Unused for workers, who have no dedicated payments tab.
  String get paymentsSectionLabel => switch (partyType) {
        LedgerPartyType.worker => 'Payments',
        LedgerPartyType.supplier => 'Deposits',
        LedgerPartyType.customer => 'Payments',
      };

  List<LedgerEntryType> get entryTypes => LedgerEntryType.forParty(partyType);
}

final ledgerVocabularyProvider =
    Provider.family<LedgerVocabulary, LedgerPartyType>(
  (ref, type) => LedgerVocabulary(type),
);
